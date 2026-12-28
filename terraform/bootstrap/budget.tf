# Sends an email when the account has used $25 and $50 of its AWS credit.
# It only sends emails. It does not stop anything.
resource "aws_budgets_budget" "credit" {
  name         = "maor-gym-credit"
  budget_type  = "COST"
  limit_amount = "100"
  limit_unit   = "USD"

  # One long period, because a monthly budget would start again from zero every month.
  # AWS deletes the budget after the end date.
  time_unit         = "CUSTOM"
  time_period_start = "2026-12-01_00:00"
  time_period_end   = "2027-12-31_00:00"

  # Count the full price of the usage. Otherwise the cost is zero while the credit pays for it.
  cost_types {
    include_credit = false
    include_refund = false
  }

  dynamic "notification" {
    for_each = toset(["25", "50"])

    content {
      notification_type          = "ACTUAL"
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value
      threshold_type             = "ABSOLUTE_VALUE"
      subscriber_email_addresses = [var.budget_alert_email]
    }
  }
}
