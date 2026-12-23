# Stable entry point every caller invokes (API Gateway, streams, Scheduler,
# other Lambdas). New code goes live by publishing a version and shifting
# this alias with CodeDeploy (orchestration/lambda-releases) - so Terraform only
# creates the alias and never moves it afterwards, or every apply would
# undo (or race) a release.
resource "aws_lambda_alias" "live" {
  name             = "live"
  function_name    = aws_lambda_function.this.function_name
  function_version = aws_lambda_function.this.version

  lifecycle {
    ignore_changes = [function_version, routing_config]
  }
}

# Async invokes (features send email/SMS with InvocationType=Event) are never
# retried by Lambda, so a message is never sent twice; the caller records
# "sent" before invoking. A notice that failed is kept in the failed-notices
# queue (failures.tf) for a person to look at.
resource "aws_lambda_function_event_invoke_config" "live" {
  function_name          = aws_lambda_function.this.function_name
  qualifier              = aws_lambda_alias.live.name
  maximum_retry_attempts = 0

  destination_config {
    on_failure {
      destination = aws_sqs_queue.failed_notices.arn
    }
  }

  # Lambda checks the role may send to the queue when this is saved.
  depends_on = [aws_iam_role_policy.failed_notices]
}
