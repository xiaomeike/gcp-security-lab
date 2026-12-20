variable "keyring_name" {
    description = "Name of the Cloud KMS Key Ring"
    type = string
    default = "lab4-cmek-keyring"
}

variable "key_name" {
    description = "Name of the Cloud KMS CryptoKey"
    type = string
    default = "lab4-gcs-cmek-key"
}

variable "rotation_period" {
    description = "Automatic key roation period in seconds (default: 30 days)"
    type = string
    default = "2592000s"
}

variable "protection_level" {
    description = "Protection level for the cloud KMS CryptoKey"
    type = string
    default = "SOFTWARE"

    validation {
        condition = contains(["SOFTWARE", "HSM", "EXTERNAL", "EXTERNAL_VPC"], var.protection_level)
        error_message = "Valid values for protection_level are: SOFTWARE, HSM, EXTERNAL, or EXTERNAL_VPC"
    }
}