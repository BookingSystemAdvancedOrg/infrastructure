# Menu picture caching. Mocked AWS, nothing created:
#   terraform -chdir=network/cloudfront/private init -backend=false && terraform -chdir=network/cloudfront/private test

mock_provider "aws" {}

variables {
  environment                            = "dev"
  admin_bucket_regional_domain_name      = "admin.s3.eu-north-1.amazonaws.com"
  menu_image_bucket_regional_domain_name = "menu.s3.eu-north-1.amazonaws.com"
  backdrop_bucket_name                   = "backdrops"
  recordings_bucket_name                 = "recordings"
  canonical_host                         = ""
  legacy_hosts                           = []
  aliases                                = []
  acm_certificate_arn                    = ""
  api_origin_domain                      = "api.example.se"
  edge_secret                            = "secret"
  menu_image_cache_function_arn          = "arn:aws:cloudfront::123456789012:function/dev-menu-image-cache"
}

run "menu_pictures_get_the_cache_function" {
  command = plan

  assert {
    condition = one([for b in aws_cloudfront_distribution.this.ordered_cache_behavior :
      one([for f in b.function_association : "${f.event_type} ${f.function_arn}"]) if b.path_pattern == "/menu-images/*"
    ]) == "viewer-response ${var.menu_image_cache_function_arn}"
    error_message = "Menu pictures must get the cache header"
  }
}
