# A refund Stripe gives back after it was made must reach the function that
# owns the payment. Mocked providers, nothing created:
#   terraform -chdir=payments/stripe init -backend=false && terraform -chdir=payments/stripe test

mock_provider "aws" {}
mock_provider "stripe" {}

variables {
  environment             = "dev"
  reservation_webhook_url = "https://reservation.example.se/"
  order_webhook_url       = "https://order.example.se/"
  catering_webhook_url    = "https://catering.example.se/"
  platform_webhook_url    = "https://platform.example.se/"
}

run "every_payment_endpoint_hears_of_a_failed_refund" {
  command = plan

  assert {
    condition     = contains(stripe_webhook_endpoint.reservation.enabled_events, "refund.failed")
    error_message = "stripe-webhook must get refund.failed (gift cards and event tickets)"
  }

  assert {
    condition     = contains(stripe_webhook_endpoint.order.enabled_events, "refund.failed")
    error_message = "webhook-payment-intent must get refund.failed"
  }

  assert {
    condition     = contains(stripe_webhook_endpoint.catering.enabled_events, "refund.failed")
    error_message = "catering-stripe-webhook must get refund.failed"
  }
}
