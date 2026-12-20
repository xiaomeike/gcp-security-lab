output "secret_id" {
    value = google_secret_manager_secret.db_password.secret_id
}

output "app_sa_email" {
    value = google_service_account.app_sa.email
}