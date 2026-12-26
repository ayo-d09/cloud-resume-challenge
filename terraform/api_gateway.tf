# API Gateway REST API for the portfolio:
#   GET /count          -> increments the visitor counter directly in DynamoDB
#   GET /contributions  -> proxies GitHub's public contribution calendar HTML
#
# This intentionally avoids AWS Lambda so the visitor counter and GitHub
# activity keep working even when Lambda is unavailable in the account.

data "aws_iam_policy_document" "visitor_counter_apigw_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["apigateway.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "visitor_counter_apigw" {
  name               = "visitor-counter-apigw"
  description        = "Allows API Gateway to increment the portfolio visitor counter"
  assume_role_policy = data.aws_iam_policy_document.visitor_counter_apigw_assume_role.json
}

data "aws_iam_policy_document" "visitor_counter_apigw_policy" {
  statement {
    effect    = "Allow"
    actions   = ["dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.visitor_count.arn]
  }
}

resource "aws_iam_role_policy" "visitor_counter_apigw_policy" {
  name   = "visitor-count-update"
  role   = aws_iam_role.visitor_counter_apigw.id
  policy = data.aws_iam_policy_document.visitor_counter_apigw_policy.json
}

resource "aws_api_gateway_rest_api" "portfolio" {
  name        = "portfolio-api"
  description = "Portfolio visitor counter and GitHub contributions proxy"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# ---------------------------------------------------------------------------
# /count -> DynamoDB UpdateItem
# ---------------------------------------------------------------------------
resource "aws_api_gateway_resource" "count" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  parent_id   = aws_api_gateway_rest_api.portfolio.root_resource_id
  path_part   = "count"
}

resource "aws_api_gateway_method" "count" {
  rest_api_id   = aws_api_gateway_rest_api.portfolio.id
  resource_id   = aws_api_gateway_resource.count.id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_method_response" "count" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.count.id
  http_method = aws_api_gateway_method.count.http_method
  status_code = "200"

  response_models = {
    "application/json" = "Empty"
  }

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin" = false
    "method.response.header.Content-Type"                = false
  }
}

resource "aws_api_gateway_integration" "count" {
  rest_api_id             = aws_api_gateway_rest_api.portfolio.id
  resource_id             = aws_api_gateway_resource.count.id
  http_method             = aws_api_gateway_method.count.http_method
  type                    = "AWS"
  integration_http_method = "POST"
  uri                     = "arn:aws:apigateway:${var.region}:dynamodb:action/UpdateItem"
  credentials             = aws_iam_role.visitor_counter_apigw.arn
  passthrough_behavior    = "NEVER"

  request_templates = {
    "application/json" = jsonencode({
      TableName                 = aws_dynamodb_table.visitor_count.name
      Key                       = { id = { S = "visitor_count" } }
      UpdateExpression          = "ADD #count :inc"
      ExpressionAttributeNames  = { "#count" = "count" }
      ExpressionAttributeValues = { ":inc" = { N = "1" } }
      ReturnValues              = "UPDATED_NEW"
    })
  }
}

resource "aws_api_gateway_integration_response" "count" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.count.id
  http_method = aws_api_gateway_method.count.http_method
  status_code = aws_api_gateway_method_response.count.status_code

  response_templates = {
    "application/json" = "{\"count\": $input.json('$.Attributes.count.N')}"
  }

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin" = "'*'"
    "method.response.header.Content-Type"                = "'application/json'"
  }

  depends_on = [aws_api_gateway_integration.count]
}

resource "aws_api_gateway_method" "count_options" {
  rest_api_id   = aws_api_gateway_rest_api.portfolio.id
  resource_id   = aws_api_gateway_resource.count.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_method_response" "count_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.count.id
  http_method = aws_api_gateway_method.count_options.http_method
  status_code = "204"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = false
    "method.response.header.Access-Control-Allow-Methods" = false
    "method.response.header.Access-Control-Allow-Headers" = false
    "method.response.header.Access-Control-Max-Age"       = false
  }
}

resource "aws_api_gateway_integration" "count_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.count.id
  http_method = aws_api_gateway_method.count_options.http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_integration_response" "count_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.count.id
  http_method = aws_api_gateway_method.count_options.http_method
  status_code = aws_api_gateway_method_response.count_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS'"
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Accept'"
    "method.response.header.Access-Control-Max-Age"       = "'86400'"
  }

  depends_on = [aws_api_gateway_integration.count_options]
}

# ---------------------------------------------------------------------------
# /contributions -> GitHub contribution calendar (HTTP proxy)
# ---------------------------------------------------------------------------
resource "aws_api_gateway_resource" "contributions" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  parent_id   = aws_api_gateway_rest_api.portfolio.root_resource_id
  path_part   = "contributions"
}

resource "aws_api_gateway_method" "contributions" {
  rest_api_id   = aws_api_gateway_rest_api.portfolio.id
  resource_id   = aws_api_gateway_resource.contributions.id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_method_response" "contributions" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.contributions.id
  http_method = aws_api_gateway_method.contributions.http_method
  status_code = "200"

  response_models = {
    "text/html" = "Empty"
  }

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin" = false
  }
}

resource "aws_api_gateway_integration" "contributions" {
  rest_api_id             = aws_api_gateway_rest_api.portfolio.id
  resource_id             = aws_api_gateway_resource.contributions.id
  http_method             = aws_api_gateway_method.contributions.http_method
  type                    = "HTTP"
  integration_http_method = "GET"
  uri                     = "https://github.com/users/ayo-d09/contributions"
  passthrough_behavior    = "WHEN_NO_MATCH"

  request_parameters = {
    "integration.request.header.Accept"          = "'text/html,application/xhtml+xml'"
    "integration.request.header.User-Agent"      = "'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36'"
    "integration.request.header.Accept-Encoding" = "'identity'"
  }
}

resource "aws_api_gateway_integration_response" "contributions" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.contributions.id
  http_method = aws_api_gateway_method.contributions.http_method
  status_code = aws_api_gateway_method_response.contributions.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin" = "'*'"
  }

  depends_on = [aws_api_gateway_integration.contributions]
}

resource "aws_api_gateway_method" "contributions_options" {
  rest_api_id   = aws_api_gateway_rest_api.portfolio.id
  resource_id   = aws_api_gateway_resource.contributions.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_method_response" "contributions_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.contributions.id
  http_method = aws_api_gateway_method.contributions_options.http_method
  status_code = "204"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = false
    "method.response.header.Access-Control-Allow-Methods" = false
    "method.response.header.Access-Control-Allow-Headers" = false
    "method.response.header.Access-Control-Max-Age"       = false
  }
}

resource "aws_api_gateway_integration" "contributions_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.contributions.id
  http_method = aws_api_gateway_method.contributions_options.http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_integration_response" "contributions_options" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  resource_id = aws_api_gateway_resource.contributions.id
  http_method = aws_api_gateway_method.contributions_options.http_method
  status_code = aws_api_gateway_method_response.contributions_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS'"
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Accept'"
    "method.response.header.Access-Control-Max-Age"       = "'86400'"
  }

  depends_on = [aws_api_gateway_integration.contributions_options]
}

resource "aws_api_gateway_deployment" "portfolio" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id

  triggers = {
    redeployment = "v1"
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_api_gateway_integration.count,
    aws_api_gateway_integration_response.count,
    aws_api_gateway_integration.count_options,
    aws_api_gateway_integration_response.count_options,
    aws_api_gateway_integration.contributions,
    aws_api_gateway_integration_response.contributions,
    aws_api_gateway_integration.contributions_options,
    aws_api_gateway_integration_response.contributions_options,
  ]
}

resource "aws_api_gateway_stage" "portfolio" {
  rest_api_id   = aws_api_gateway_rest_api.portfolio.id
  deployment_id = aws_api_gateway_deployment.portfolio.id
  stage_name    = "prod"
  description   = "Production stage"
}

resource "aws_api_gateway_method_settings" "portfolio" {
  rest_api_id = aws_api_gateway_rest_api.portfolio.id
  stage_name  = aws_api_gateway_stage.portfolio.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = true
    logging_level          = "OFF"
    data_trace_enabled     = false
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}

output "api_endpoint" {
  value = "https://${aws_api_gateway_rest_api.portfolio.id}.execute-api.${var.region}.amazonaws.com/${aws_api_gateway_stage.portfolio.stage_name}"
}
