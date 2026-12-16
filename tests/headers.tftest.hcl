# Run: tofu test

// The real ns provider is used so that ns_env_variables interpolates; only the data sources that call Nullstone are overridden.
provider "ns" {
  organization = "test"
}

override_data {
  target = data.ns_workspace.this
  values = {
    stack_name = "primary"
    block_name = "site"
    block_ref  = "site-abc"
    env_name   = "dev"
    aws_tags   = { "Stack" = "primary" }
  }
}

override_data {
  target = data.ns_app_env.this
  values = { version = "1.0.0" }
}

override_data {
  target = data.ns_connection.subdomain
  values = {
    outputs = {
      zone_id         = "Z123"
      fqdn            = "site.example.com."
      certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
    }
  }
}

mock_provider "aws" {
  mock_resource "aws_cloudfront_distribution" {
    defaults = { arn = "arn:aws:cloudfront::123456789012:distribution/E123" }
  }
  mock_resource "aws_cloudwatch_log_delivery_destination" {
    defaults = { arn = "arn:aws:logs:us-east-1:123456789012:delivery-destination:site" }
  }
  mock_data "aws_cloudfront_response_headers_policy" {
    defaults = {
      id                           = "base-policy"
      cors_config                  = []
      custom_headers_config        = []
      remove_headers_config        = []
      security_headers_config      = []
      server_timing_headers_config = []
    }
  }
}

mock_provider "aws" {
  alias = "domain"
}

mock_provider "aws" {
  alias = "cert"
}

variables {
  app_metadata = {
    s3_domain_name = "bucket.s3.amazonaws.com"
    s3_bucket_id   = "bucket"
    log_group_arn  = "arn:aws:logs:us-east-1:123456789012:log-group:/site"
  }
}

run "interpolates_custom_response_headers" {
  command = plan

  variables {
    custom_response_headers = {
      "X-Workspace"        = "{{ NULLSTONE_STACK }}/{{NULLSTONE_BLOCK}}/{{  NULLSTONE_ENV  }}"
      "X-Envs"             = "{{ NULLSTONE_ENV }},{{ NULLSTONE_ENV }}"
      "Permissions-Policy" = "camera=(), geolocation=()"
      "X-Unknown"          = "{{ OTHER }} $1 NULLSTONE_ENV"
    }
  }

  assert {
    condition = { for k, v in local.custom_headers : v.header => v.value } == {
      "X-Workspace"        = "primary/site/dev"
      "X-Envs"             = "dev,dev"
      "Permissions-Policy" = "camera=(), geolocation=()"
      "X-Unknown"          = "{{ OTHER }} $1 NULLSTONE_ENV"
    }
    error_message = "NULLSTONE_STACK, NULLSTONE_BLOCK, and NULLSTONE_ENV must be interpolated; other text must be unchanged"
  }
}

run "interpolates_enforced_csp" {
  command = plan

  variables {
    content_security_policy = {
      policy = <<EOF
default-src 'self';
connect-src https://api.{{ NULLSTONE_ENV }}.example.com https://{{NULLSTONE_STACK}}-{{ NULLSTONE_BLOCK }}.example.com
EOF
    }
  }

  assert {
    condition     = one(local.csp_blocks).content_security_policy == "default-src 'self'; connect-src https://api.dev.example.com https://primary-site.example.com"
    error_message = "content_security_policy.policy must be interpolated"
  }
}

run "interpolates_report_only_csp" {
  command = plan

  variables {
    content_security_policy = {
      policy      = "connect-src https://api.{{ NULLSTONE_ENV }}.example.com"
      report_only = true
    }
  }

  assert {
    condition     = local.custom_headers["content-security-policy-report-only"].value == "connect-src https://api.dev.example.com"
    error_message = "report-only policy must be interpolated"
  }
}

run "no_policy_by_default" {
  command = plan

  assert {
    condition     = local.csp == null && length(aws_cloudfront_response_headers_policy.this) == 0
    error_message = "a headers policy must not be created when neither input is set"
  }
}
