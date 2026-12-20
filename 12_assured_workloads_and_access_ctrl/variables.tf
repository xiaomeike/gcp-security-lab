variable "billing_account_id" {
  description = "Auto-loaded from TF_VAR_billing_account_id in config/lab.env"
  type        = string
  default     = ""
}

variable "compliance_regime" {
  description = "Assured Workloads compliance regime (e.g., US_REGIONAL_ACCESS, FEDRAMP_MODERATE, EU_REGIONS_AND_SUPPORT)."
  type        = string
  default     = "US_REGIONAL_ACCESS"
}

variable "resource_location_allowlist" {
  type    = list(string)
  default = ["in:us-locations"]
}

variable "security_contact_email" {
  description = "Email for Essential Contacts (SECURITY & LEGAL notifications / Access Approval)."
  type        = string
}

variable "enable_assured_workload" {
  description = "Set true if running with roles/assuredworkloads.admin at Org/Folder level."
  type        = bool
  default     = false
}

variable "enable_org_policy_location" {
  description = "Set true if caller holds roles/orgpolicy.policyAdmin on the project."
  type        = bool
  default     = true
}

variable "enable_access_approval" {
  description = "Set true to enroll project in Access Approval (requires Org AXT entitlement in production)."
  type        = bool
  default     = true
}