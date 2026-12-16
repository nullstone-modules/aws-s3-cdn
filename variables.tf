variable "app_metadata" {
  description = <<EOF
Nullstone automatically injects metadata from the app module into this module through this variable.
This variable is a reserved variable for capabilities.
EOF

  type    = map(string)
  default = {}
}

locals {
  // Older versions of the static site module don't have this, fallback to versioned assets
  artifacts_key_template = try(var.app_metadata["artifacts_key_template"], "{{app-version}}/")
  log_group_name         = try(var.app_metadata["log_group_name"], "")
  log_group_arn          = try(var.app_metadata["log_group_arn"], "")
}

variable "enable_www" {
  type        = bool
  description = "Enable/Disable creating www.<domain> DNS record in addition to <domain> DNS record for hosted site"
  default     = true
}

variable "redirect_www" {
  type        = bool
  default     = false
  description = <<EOF
Redirect `www.<domain>` to `<domain>` instead of serving the same content on both hosts.
When enabled, a CloudFront Function answers requests to `www.<domain>` with an `HTTP 301` to `https://<domain>`, preserving path and query string.
This has no effect unless `enable_www` is true.
EOF
}

variable "default_document" {
  type        = string
  description = "The default document to use when hitting the root of the site."
  default     = "index.html"
}

variable "notfound_behavior" {
  type = object({
    enabled : bool
    spa_mode : bool
    document : string
  })

  default = {
    enabled  = true
    spa_mode = true
    document = "404.html"
  }

  description = <<EOF
This configures behavior when a file is not found.
If `spa_mode` is on, all not found errors will respond with `HTTP 200` serving `default_document`.
Otherwise, will respond with `HTTP 404` serving `document`.
EOF
}

variable "clean_urls" {
  type = object({
    enabled : bool
    mode : string
  })

  default = {
    enabled = false
    mode    = "redirect"
  }

  validation {
    condition     = contains(["redirect", "rewrite"], var.clean_urls.mode)
    error_message = "clean_urls.mode must be \"redirect\" or \"rewrite\"."
  }

  description = <<EOF
Serve extension-less URLs for a site whose files end in `.html`.
When enabled, a CloudFront Function maps `/docs/page` to `/docs/page.html` and `/docs/` to `/docs/index.html`.
Requests that already name a file (any extension) pass through untouched.
`mode = "redirect"` answers extension-less paths with an `HTTP 301` to the `.html` URL, keeping `.html` as the canonical form.
`mode = "rewrite"` serves the `.html` file silently, making the extension-less URL canonical.
Trailing-slash paths are always rewritten, never redirected, because `/docs/` is already a canonical form.
EOF
}

variable "cache_policy" {
  type        = string
  default     = "Managed-CachingOptimized"
  description = <<EOF
Set the policy for how the CDN caches objects.
By default, the CDN is configured with `Managed-CachingOptimized`.
You can choose a custom policy or AWS-managed policy.
All AWS-managed policies have a `Managed-` prefix.
EOF
}

variable "response_headers_policy" {
  type        = string
  default     = "Managed-CORS-with-preflight-and-SecurityHeadersPolicy"
  description = <<EOF
Set the policy for the response headers on the CDN.
By default, the CDN is configured with CORS (preflight) and security headers.
You can choose a custom policy or AWS-managed policy.
All AWS-managed policies have a `Managed-` prefix.
EOF
}

variable "content_security_policy" {
  type = object({
    policy      = string
    report_only = optional(bool, false)
  })
  default = null

  validation {
    condition     = var.content_security_policy == null ? true : length(trimspace(replace(var.content_security_policy.policy, "/\\s+/", " "))) > 0
    error_message = "content_security_policy.policy must not be empty."
  }

  validation {
    condition     = var.content_security_policy == null ? true : length(trimspace(replace(var.content_security_policy.policy, "/\\s+/", " "))) <= 1783
    error_message = "content_security_policy.policy must be 1,783 characters or fewer after whitespace is collapsed (CloudFront limit)."
  }

  description = <<EOF
Send a `Content-Security-Policy` header on every response, including `env.json`.

Format:
```
{
  "policy": "default-src 'self'; img-src 'self' data:; script-src 'self' https://cdn.example.com",
  "report_only": false
}
```
- `policy` (required): the header value; directives separated by `;`.
- `report_only` (optional, default `false`)

Newlines and repeated whitespace in `policy` are collapsed, so it can be written as a heredoc.
`report_only = true` sends `Content-Security-Policy-Report-Only` instead, to try a policy without enforcing it.
The following identifiers are supported for interpolation in `policy`:
  {{ NULLSTONE_STACK }}
  {{ NULLSTONE_BLOCK }}
  {{ NULLSTONE_ENV }}
The headers from `response_headers_policy` are still sent.
CloudFront limits the policy to 1,783 characters.
EOF
}

variable "custom_response_headers" {
  type    = map(string)
  default = {}

  validation {
    condition     = alltrue([for name in keys(var.custom_response_headers) : !contains(["content-security-policy", "content-security-policy-report-only"], lower(name))])
    error_message = "Use content_security_policy to set Content-Security-Policy or Content-Security-Policy-Report-Only."
  }

  validation {
    condition     = length(distinct([for name in keys(var.custom_response_headers) : lower(name)])) == length(var.custom_response_headers)
    error_message = "custom_response_headers has the same header name more than once (header names are case-insensitive)."
  }

  validation {
    condition     = alltrue([for value in values(var.custom_response_headers) : length(value) <= 1783])
    error_message = "Each custom_response_headers value must be 1,783 characters or fewer (CloudFront limit)."
  }

  description = <<EOF
Additional headers to send on every response, including `env.json` (e.g. `Permissions-Policy`).
The following identifiers are supported for interpolation in header values:
  {{ NULLSTONE_STACK }}
  {{ NULLSTONE_BLOCK }}
  {{ NULLSTONE_ENV }}
Each header overrides the same header from the origin and from `response_headers_policy`.
The other headers from `response_headers_policy` are still sent.
CloudFront allows 10 custom headers per policy, including those in `response_headers_policy` and `Content-Security-Policy-Report-Only`.
EOF
}
