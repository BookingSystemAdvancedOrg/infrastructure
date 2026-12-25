# Compression and menu picture caching. Mocked AWS, nothing created:
#   terraform -chdir=network/cloudfront/public init -backend=false && terraform -chdir=network/cloudfront/public test

mock_provider "aws" {}

variables {
  environment                            = "dev"
  customer_bucket_regional_domain_name   = "site.s3.eu-north-1.amazonaws.com"
  menu_image_bucket_regional_domain_name = "menu.s3.eu-north-1.amazonaws.com"
}

override_resource {
  target          = aws_cloudfront_function.menu_image_cache
  override_during = plan
  values = {
    arn = "arn:aws:cloudfront::123456789012:function/dev-menu-image-cache"
  }
}

run "behaviours" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.this.default_cache_behavior[0].compress
    error_message = "The site must be served compressed"
  }

  assert {
    condition     = one([for f in aws_cloudfront_distribution.this.ordered_cache_behavior[0].function_association : "${f.event_type} ${f.function_arn}"]) == "viewer-response ${aws_cloudfront_function.menu_image_cache.arn}"
    error_message = "Menu pictures must get the cache header"
  }

  # Error pages answer index.html with 200 here: only a picture may be cached.
  assert {
    condition     = strcontains(aws_cloudfront_function.menu_image_cache.code, "indexOf('image/') === 0") && strcontains(aws_cloudfront_function.menu_image_cache.code, "public, max-age=31536000, immutable")
    error_message = "Only a picture may be cached for a year"
  }
}
