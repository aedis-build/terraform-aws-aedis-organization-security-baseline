variable "allowed_regions" {
  description = "Regions the member accounts may use. Everything regional outside them is denied by the region-allowlist policy, and the regional settings of the account baseline are applied in each of them."
  type        = set(string)

  validation {
    condition     = length(var.allowed_regions) > 0
    error_message = "Give at least one region."
  }
}

variable "security_contact" {
  description = "Security alternate contact of every account: who AWS writes to about a security event. Use a role mailbox, not a person."
  type = object({
    name  = string
    title = string
    email = string
    phone = string
  })
}

variable "budget" {
  description = "Monthly cost budget of the whole organization, in US dollars, with e-mail alerts at 50, 80 and 100% of the actual spend and 100% of the forecast. null creates no budget."
  type = object({
    monthly_usd  = number
    alert_emails = list(string)
  })
  default = null

  validation {
    condition     = var.budget == null ? true : var.budget.monthly_usd > 0 && length(var.budget.alert_emails) > 0 && length(var.budget.alert_emails) <= 10
    error_message = "budget needs a positive monthly_usd and 1 to 10 alert_emails."
  }
}

variable "accounts" {
  description = "Member accounts to create, by name. email is the root e-mail of the account and must be unique in AWS; tags are the account tags."
  type = map(object({
    email = string
    tags  = optional(map(string), {})
  }))
  default = {}
}

variable "logs_retention_days" {
  description = "Days the trail bucket keeps each log file."
  type        = number
  default     = 90

  validation {
    condition     = var.logs_retention_days >= 1
    error_message = "logs_retention_days must be at least 1."
  }
}
