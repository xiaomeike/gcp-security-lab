variable "subnet_cidr" {
  description = "Primary CIDR block for the Lab 09 private subnet"
  type        = string
  default     = "10.90.0.0/24"
}

variable "psc_internal_ip" {
  description = "Internal IP for the PSC endpoint targeting Google APIs (all-apis)"
  type        = string
  default     = "10.90.100.10"
}