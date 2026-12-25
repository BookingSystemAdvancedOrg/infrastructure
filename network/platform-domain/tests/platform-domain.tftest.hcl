# Mail on the bare domain, and menu picture caching. Mocked AWS, nothing created:
#   terraform -chdir=network/platform-domain init -backend=false && terraform -chdir=network/platform-domain test

mock_provider "aws" {}

mock_provider "aws" {
  alias = "us_east_1"
}

override_resource {
  target          = aws_acm_certificate.wildcard
  override_during = plan
  values = {
    domain_validation_options = []
    arn                       = "arn:aws:acm:us-east-1:123456789012:certificate/abc"
  }
}

variables {
  environment                             = "prod"
  platform_domain                         = "example.se"
  menu_image_bucket_regional_domain_name  = "menu.s3.eu-north-1.amazonaws.com"
  customer_bucket_regional_domain_name    = "site.s3.eu-north-1.amazonaws.com"
  admin_distribution_domain_name          = "a.cloudfront.net"
  platform_admin_distribution_domain_name = "b.cloudfront.net"
  legacy_admin_app_hostname               = "restaurant.example.se"
  admin_app_hostname                      = "restaurang.example.se"
  platform_admin_hostname                 = "admin.example.se"
  site_response_headers_policy_id         = "policy"
  menu_image_cache_function_arn           = "arn:aws:cloudfront::123456789012:function/menu-image-cache"
  apex_txt_records                        = ["google-site-verification=abc"]
}

run "monitor_reports_only" {
  command = plan

  assert {
    condition     = aws_route53_record.apex_dmarc.name == "_dmarc.example.se" && aws_route53_record.apex_dmarc.records == toset(["v=DMARC1; p=none"])
    error_message = "monitor must publish p=none on the bare domain"
  }

  assert {
    condition     = aws_route53_record.apex_txt[0].records == toset(["google-site-verification=abc"]) && aws_route53_record.apex_txt[0].allow_overwrite
    error_message = "monitor must keep the site verification and add no SPF"
  }

  assert {
    condition     = aws_route53_record.dmarc.name == "_dmarc.mail.example.se" && aws_route53_record.dmarc.records == toset(["v=DMARC1; p=none;"])
    error_message = "mail.<domain> keeps its own record"
  }
}

run "locked_refuses_and_keeps_the_verification" {
  command = plan

  variables {
    apex_mail_policy = "locked"
  }

  assert {
    condition     = aws_route53_record.apex_dmarc.records == toset(["v=DMARC1; p=reject; adkim=s; aspf=s;"])
    error_message = "locked must reject"
  }

  assert {
    condition     = aws_route53_record.apex_txt[0].records == toset(["google-site-verification=abc", "v=spf1 -all"])
    error_message = "locked must keep the site verification beside the SPF record"
  }

  assert {
    condition     = aws_route53_record.dmarc.records == toset(["v=DMARC1; p=none;"])
    error_message = "mail.<domain> keeps its own record"
  }
}

run "a_zone_without_verifications_has_no_empty_record" {
  command = plan

  variables {
    apex_txt_records = []
  }

  assert {
    condition     = length(aws_route53_record.apex_txt) == 0
    error_message = "No TXT values, no record"
  }
}

run "menu_pictures_on_tenant_sites_get_the_cache_function" {
  command = plan

  variables {
    tenant_sites_enabled = true
  }

  assert {
    condition = one([for b in aws_cloudfront_multitenant_distribution.tenant_sites[0].cache_behavior :
      one([for f in b.function_association : "${f.event_type} ${f.function_arn}"]) if b.path_pattern == "/menu-images/*"
    ]) == "viewer-response ${var.menu_image_cache_function_arn}"
    error_message = "Menu pictures on tenant sites must get the cache header"
  }
}
