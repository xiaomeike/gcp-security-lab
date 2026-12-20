variable "condition_ttl_minutes" {
    description = "Human principal (user:email@domain) running the lab tests"
    type = string
    default = 45
}

variable "enable_deny_policy" {
    description = "Tottle IAM Deny v2 policy (set false if org-level Deny API qupta/perms are restricted)"
    type = bool
    default = true
}

variable "allowed_env_tag_value" {
    description = "Tag value short name granting exemption from the Deny policy"
    type = string
    default = "sandbox"
}
