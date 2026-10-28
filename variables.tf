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

variable "gone_paths" {
  type    = list(string)
  default = []

  validation {
    condition     = alltrue([for p in var.gone_paths : substr(p, 0, 1) == "/"])
    error_message = "Each gone_paths entry must be an absolute URI path starting with \"/\" (e.g. \"/docs/whats-new\")."
  }

  description = <<EOF
URI paths that no longer exist and should answer `HTTP 410 Gone`.
When non-empty, a CloudFront Function answers a request whose path exactly matches an entry with a `410` before any `clean_urls` redirect or rewrite,
so a retired `/docs/whats-new` is reported as gone instead of `301` to `/docs/whats-new.html` and then `404`.
Matching is on the path only (query strings are ignored) and is case-sensitive; list each variant you want retired (e.g. both `/old` and `/old/`).
Search engines drop a `410` URL from their index faster than a `404`.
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
