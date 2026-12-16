# CDN for S3 Site

Creates an AWS CloudFront Distribution (CDN) with an SSL Certificate against a subdomain created as another block.



## Inputs

- `enable_www: bool` - (Default: true) Enable/Disable creating www.<domain> DNS record 
in addition to <subdomain> DNS record for site hosted on CDN
- `redirect_www: bool` - (Default: false) Redirect `www.<domain>` to `<domain>` with an `HTTP 301`, preserving path and query string.
  Requires `enable_www = true`. When false, `www.<domain>` serves the same content as `<domain>`.
- `enable_404page: bool` - (Default: false) Enable/Disable custom 404 page within s3 bucket. If enabled, bucket must contain 404.html.
- `clean_urls: object` - (Default: `{ enabled = false, mode = "redirect" }`) Serve extension-less URLs for sites whose files end in `.html`.
  A CloudFront Function maps `/page` to `/page.html` and `/dir/` to `/dir/index.html`; requests that already name a file pass through.
  `mode = "redirect"` answers `/page` with an `HTTP 301` to `/page.html`, keeping `.html` canonical (use this for an existing site to avoid re-indexing).
  `mode = "rewrite"` serves `/page.html` at `/page` silently, making the extension-less URL canonical (use this for a new site, or with VitePress `cleanUrls: true`).

- `response_headers_policy: string` - (Default: `Managed-CORS-with-preflight-and-SecurityHeadersPolicy`) Name of the CloudFront response headers policy to use.
- `content_security_policy: object` - (Default: `null`) `{ policy = string, report_only = optional(bool, false) }`. Sends `Content-Security-Policy` on every response, including `env.json`.
  Whitespace in `policy` is collapsed, so a heredoc works. `report_only = true` sends `Content-Security-Policy-Report-Only` instead.
  Limit: 1,783 characters. Nonces are not supported; use hashes or host allowlists.
- `custom_response_headers: map(string)` - (Default: `{}`) Additional response headers, e.g. `Permissions-Policy`. Limit: 10 headers.

`content_security_policy.policy` and `custom_response_headers` values support interpolation of `{{ NULLSTONE_STACK }}`, `{{ NULLSTONE_BLOCK }}`, and `{{ NULLSTONE_ENV }}`.

Setting `content_security_policy` or `custom_response_headers` creates a response headers policy that copies `response_headers_policy` and adds these headers, so its CORS and security headers are still sent.

## Outputs

- `cdn_arn: string` - CloudFront Distribution ARN
- `cert_arn: string` - SSL Certificate ARN
