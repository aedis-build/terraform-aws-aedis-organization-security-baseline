variable "regions" {
  description = "Regions that receive the regional settings (EBS encryption, snapshot block, IMDSv2, access analyzer). The same list as the allowed regions of the organization."
  type        = set(string)

  validation {
    condition     = length(var.regions) > 0
    error_message = "Give at least one region."
  }
}

variable "security_contact" {
  description = "Security alternate contact of the account: who AWS writes to about a security event. Use a role mailbox, not a person."
  type = object({
    name  = string
    title = string
    email = string
    phone = string
  })
}
