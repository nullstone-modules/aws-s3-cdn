// We are using ns_env_variables to interpolate content_security_policy and custom_response_headers.
// Header names (e.g. `Permissions-Policy`) are not valid env variable keys, so each value is keyed by its position.
data "ns_env_variables" "headers" {
  input_env_variables = merge(
    { for i, name in keys(var.custom_response_headers) : "HEADER_${i}" => var.custom_response_headers[name] },
    {
      NULLSTONE_STACK         = local.stack_name
      NULLSTONE_BLOCK         = local.block_name
      NULLSTONE_ENV           = local.env_name
      CONTENT_SECURITY_POLICY = try(var.content_security_policy.policy, "")
    },
  )
  input_secrets = tomap({})
}

locals {
  interpolated_csp            = data.ns_env_variables.headers.env_variables["CONTENT_SECURITY_POLICY"]
  interpolated_custom_headers = { for i, name in keys(var.custom_response_headers) : name => data.ns_env_variables.headers.env_variables["HEADER_${i}"] }

  base_headers  = data.aws_cloudfront_response_headers_policy.this
  base_security = try(local.base_headers.security_headers_config[0], null)

  // Collapse whitespace so `policy` can be written as a heredoc
  csp             = var.content_security_policy == null ? null : trimspace(replace(local.interpolated_csp, "/\\s+/", " "))
  csp_enforced    = local.csp != null && !try(var.content_security_policy.report_only, false)
  csp_report_only = local.csp != null && try(var.content_security_policy.report_only, false)

  // An enforced CSP replaces the base policy's CSP; otherwise the base CSP (if any) is kept
  csp_blocks = local.csp_enforced ? [{ content_security_policy = local.csp, override = true }] : [
    for c in try(local.base_security.content_security_policy, []) : { content_security_policy = c.content_security_policy, override = c.override } if c.content_security_policy != ""
  ]

  // Header names are case-insensitive; inputs win over the base policy's custom headers
  base_custom_headers = {
    for item in flatten([for c in local.base_headers.custom_headers_config : tolist(c.items)]) :
    lower(item.header) => { header = item.header, value = item.value, override = item.override }
  }
  input_custom_headers = {
    for name, value in merge(
      local.interpolated_custom_headers,
      local.csp_report_only ? { "Content-Security-Policy-Report-Only" = local.csp } : {},
    ) : lower(name) => { header = name, value = value, override = true }
  }
  custom_headers = merge(local.base_custom_headers, local.input_custom_headers)

  create_headers_policy      = local.csp != null || length(var.custom_response_headers) > 0
  response_headers_policy_id = local.create_headers_policy ? aws_cloudfront_response_headers_policy.this[0].id : local.base_headers.id
}

// A cache behavior takes one response headers policy.
// This clones `response_headers_policy` and adds `content_security_policy` and `custom_response_headers` on top.
// Only created when one of those inputs is set; otherwise the behaviors use `response_headers_policy` directly.
resource "aws_cloudfront_response_headers_policy" "this" {
  count = local.create_headers_policy ? 1 : 0

  name    = "${local.resource_name}-headers"
  comment = "${var.response_headers_policy} with custom headers for ${local.block_name}"

  dynamic "cors_config" {
    for_each = local.base_headers.cors_config

    content {
      access_control_allow_credentials = cors_config.value.access_control_allow_credentials
      access_control_max_age_sec       = cors_config.value.access_control_max_age_sec
      origin_override                  = cors_config.value.origin_override

      // AWS-managed policies leave allow_headers (and SimpleCORS, allow_methods) empty, which a custom policy cannot.
      // Fall back to the closest equivalent: any header, simple methods.
      access_control_allow_headers {
        items = coalescelist(flatten([for h in cors_config.value.access_control_allow_headers : tolist(h.items)]), ["*"])
      }
      access_control_allow_methods {
        items = coalescelist(flatten([for m in cors_config.value.access_control_allow_methods : tolist(m.items)]), ["GET", "HEAD"])
      }
      dynamic "access_control_allow_origins" {
        for_each = cors_config.value.access_control_allow_origins
        content {
          items = access_control_allow_origins.value.items
        }
      }
      dynamic "access_control_expose_headers" {
        for_each = [for h in cors_config.value.access_control_expose_headers : h if length(h.items) > 0]
        content {
          items = access_control_expose_headers.value.items
        }
      }
    }
  }

  dynamic "security_headers_config" {
    for_each = local.base_security != null || local.csp_enforced ? [1] : []

    content {
      dynamic "content_security_policy" {
        for_each = local.csp_blocks
        content {
          content_security_policy = content_security_policy.value.content_security_policy
          override                = content_security_policy.value.override
        }
      }
      dynamic "content_type_options" {
        for_each = try(local.base_security.content_type_options, [])
        content {
          override = content_type_options.value.override
        }
      }
      dynamic "frame_options" {
        for_each = try(local.base_security.frame_options, [])
        content {
          frame_option = frame_options.value.frame_option
          override     = frame_options.value.override
        }
      }
      dynamic "referrer_policy" {
        for_each = try(local.base_security.referrer_policy, [])
        content {
          referrer_policy = referrer_policy.value.referrer_policy
          override        = referrer_policy.value.override
        }
      }
      dynamic "strict_transport_security" {
        for_each = try(local.base_security.strict_transport_security, [])
        content {
          access_control_max_age_sec = strict_transport_security.value.access_control_max_age_sec
          include_subdomains         = strict_transport_security.value.include_subdomains
          preload                    = strict_transport_security.value.preload
          override                   = strict_transport_security.value.override
        }
      }
      dynamic "xss_protection" {
        for_each = try(local.base_security.xss_protection, [])
        content {
          protection = xss_protection.value.protection
          mode_block = xss_protection.value.mode_block
          // `report_uri` conflicts with `mode_block`; the data source reports an unset uri as ""
          report_uri = xss_protection.value.report_uri == "" ? null : xss_protection.value.report_uri
          override   = xss_protection.value.override
        }
      }
    }
  }

  dynamic "custom_headers_config" {
    for_each = length(local.custom_headers) > 0 ? [1] : []

    content {
      dynamic "items" {
        for_each = local.custom_headers
        content {
          header   = items.value.header
          value    = items.value.value
          override = items.value.override
        }
      }
    }
  }

  dynamic "remove_headers_config" {
    for_each = [for c in local.base_headers.remove_headers_config : c if length(c.items) > 0]

    content {
      dynamic "items" {
        for_each = remove_headers_config.value.items
        content {
          header = items.value.header
        }
      }
    }
  }

  dynamic "server_timing_headers_config" {
    for_each = [for c in local.base_headers.server_timing_headers_config : c if c.enabled]

    content {
      enabled       = server_timing_headers_config.value.enabled
      sampling_rate = server_timing_headers_config.value.sampling_rate
    }
  }
}
