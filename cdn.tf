locals {
  normalized_404_page = "/${trimprefix(var.notfound_behavior.document, "/")}"
  normal_404_behavior = {
    error_code    = 404,
    response_code = 404,
    cache_ttl     = 0,
    path          = local.normalized_404_page
  }
  normalized_default_doc = "/${trimprefix(var.default_document, "/")}"
  spa_404_behavior = {
    error_code    = 404
    response_code = 200
    cache_ttl     = 0,
    path          = local.normalized_default_doc
  }
  custom_404 = var.notfound_behavior.spa_mode ? local.spa_404_behavior : local.normal_404_behavior

  custom_errors = var.notfound_behavior.enabled ? [local.custom_404] : []

  s3_domain_name   = var.app_metadata["s3_domain_name"]
  s3_origin_id     = "S3-${var.app_metadata["s3_bucket_id"]}"
  s3_env_origin_id = "S3-Env-${var.app_metadata["s3_bucket_id"]}"

  // Use artifacts_key_template injected by the app module
  // A valid origin_path has a preceding `/` and no trailing `/`
  // `/` is invalid -- this will force empty string
  artifacts_dir = trimprefix(replace(local.artifacts_key_template, "{{app-version}}", local.app_version), "/")
  origin_path   = trimsuffix("/${local.artifacts_dir}", "/")
}

data "aws_cloudfront_cache_policy" "this" {
  name = var.cache_policy
}

data "aws_cloudfront_response_headers_policy" "this" {
  name = var.response_headers_policy
}

locals {
  // www only reaches this distribution when `enable_www` creates its alias and DNS record
  redirect_www          = var.enable_www && var.redirect_www
  gone_paths            = length(var.gone_paths) > 0
  enable_viewer_request = var.clean_urls.enabled || local.redirect_www || local.gone_paths
  viewer_request_features = compact([
    local.redirect_www ? "redirect www to apex" : "",
    local.gone_paths ? "answer 410 for ${length(var.gone_paths)} retired path(s)" : "",
    var.clean_urls.enabled ? "map extension-less URIs to .html (${var.clean_urls.mode})" : "",
  ])
}

// Runs on every viewer request to redirect www to the apex domain, answer 410 for retired paths, and/or map extension-less URIs to their `.html` file.
// Only created when `redirect_www`, `gone_paths`, or `clean_urls.enabled` is set; `function_association` below is empty otherwise.
// The resource address and function name predate `redirect_www`; they are retained so existing functions update in place.
resource "aws_cloudfront_function" "clean_urls" {
  count = local.enable_viewer_request ? 1 : 0

  name    = "${local.resource_name}-clean-urls"
  runtime = "cloudfront-js-2.0"
  comment = "Viewer request: ${join(", ", local.viewer_request_features)}"
  publish = true
  code = templatefile("${path.module}/functions/viewer_request.js.tftpl", {
    redirect_www = local.redirect_www
    apex_domain  = local.subdomain
    gone_paths   = var.gone_paths
    clean_urls   = var.clean_urls.enabled
    redirect     = var.clean_urls.mode == "redirect"
  })
}

resource "aws_cloudfront_distribution" "this" {
  enabled             = true
  price_class         = "PriceClass_All"
  comment             = "Managed by Terraform"
  tags                = local.tags
  aliases             = local.all_subdomains
  default_root_object = var.default_document

  viewer_certificate {
    acm_certificate_arn      = local.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  origin {
    domain_name = local.s3_domain_name
    origin_id   = local.s3_origin_id

    origin_path = local.origin_path

    s3_origin_config {
      origin_access_identity = aws_cloudfront_origin_access_identity.this.cloudfront_access_identity_path
    }
  }

  origin {
    domain_name = local.s3_domain_name
    origin_id   = local.s3_env_origin_id
    origin_path = ""

    s3_origin_config {
      origin_access_identity = aws_cloudfront_origin_access_identity.this.cloudfront_access_identity_path
    }
  }

  default_cache_behavior {
    allowed_methods            = ["GET", "HEAD", "OPTIONS"]
    cached_methods             = ["GET", "HEAD", "OPTIONS"]
    target_origin_id           = local.s3_origin_id
    viewer_protocol_policy     = "redirect-to-https"
    cache_policy_id            = data.aws_cloudfront_cache_policy.this.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.this.id
    compress                   = true

    dynamic "function_association" {
      for_each = aws_cloudfront_function.clean_urls

      content {
        event_type   = "viewer-request"
        function_arn = function_association.value.arn
      }
    }
  }

  ordered_cache_behavior {
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    path_pattern               = "env.json"
    target_origin_id           = local.s3_env_origin_id
    viewer_protocol_policy     = "https-only"
    cache_policy_id            = data.aws_cloudfront_cache_policy.this.id
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.this.id
    compress                   = true
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  dynamic "custom_error_response" {
    for_each = local.custom_errors

    content {
      error_code            = custom_error_response.value["error_code"]
      error_caching_min_ttl = custom_error_response.value["cache_ttl"]
      response_code         = custom_error_response.value["response_code"]
      response_page_path    = custom_error_response.value["path"]
    }
  }
}
