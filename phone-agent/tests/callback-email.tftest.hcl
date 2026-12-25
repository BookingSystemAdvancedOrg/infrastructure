# phone-agent-jobs may send the "Ring tillbaka" e-mail: it knows the
# notification function and may invoke it. Mocked AWS, plan only.

mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
}

variables {
  environment = "dev"
  region      = "eu-north-1"
  ecr_repository_urls = {
    "phone-agent"           = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent"
    "phone-agent-call"      = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-call"
    "phone-agent-jobs"      = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-jobs"
    "phone-agent-translate" = "123456789012.dkr.ecr.eu-north-1.amazonaws.com/dev-phone-agent-translate"
  }
  tenant_table_name      = "dev-tenant"
  tenant_table_arn       = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-tenant"
  location_table_name    = "dev-location"
  location_table_arn     = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-location"
  location_id_index_name = "byLocationId"
  user_table_name        = "dev-user"
  user_table_arn         = "arn:aws:dynamodb:eu-north-1:123456789012:table/dev-user"
  user_tenant_index_name = "byTenant"
  tool_function_arns = {
    "tenant-site-config"         = "arn:aws:lambda:eu-north-1:123456789012:function:dev-tenant-site-config:live"
    "get-availability"           = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-availability:live"
    "create-pending-reservation" = "arn:aws:lambda:eu-north-1:123456789012:function:dev-create-pending-reservation:live"
    "get-reservation"            = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-reservation:live"
    "mark-arrived"               = "arn:aws:lambda:eu-north-1:123456789012:function:dev-mark-arrived:live"
    "get-menu"                   = "arn:aws:lambda:eu-north-1:123456789012:function:dev-get-menu:live"
    "list-layout-version"        = "arn:aws:lambda:eu-north-1:123456789012:function:dev-list-layout-version:live"
  }
  notification_function_arn = "arn:aws:lambda:eu-north-1:123456789012:function:dev-notification:live"
  event_bus_name            = "dev-booqy-events"
  event_bus_arn             = "arn:aws:events:eu-north-1:123456789012:event-bus/dev-booqy-events"
  alert_topic_arn           = "arn:aws:sns:eu-north-1:123456789012:dev-alerts"
  voice_client              = "simulator"
  telephony_client          = "simulator"
  agent_model_client        = "simulator"
  phone_agent_model_id      = ""
}

run "jobs_can_send_the_callback_email" {
  command = plan

  assert {
    condition     = aws_lambda_function.fn["phone-agent-jobs"].environment[0].variables["NOTIFICATION_FUNCTION_NAME"] == var.notification_function_arn
    error_message = "phone-agent-jobs must know the notification function."
  }

  assert {
    condition = length([for s in local.statements["phone-agent-jobs"] : s
    if s.Action == ["lambda:InvokeFunction"] && s.Resource == var.notification_function_arn]) == 1
    error_message = "phone-agent-jobs must be allowed to invoke the notification alias."
  }
}
