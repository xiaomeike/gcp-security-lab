output "project_id" {
  value = var.project_id
}

output "secret_id" {
  value = google_secret_manager_secret.blog_db_password.secret_id
}

output "bloghost_sa_email" {
  value = google_service_account.bloghost_sa.email
}

output "db_public_ip" {
  value = google_sql_database_instance.blog_db.public_ip_address
}

output "bucket_name" {
  value = google_storage_bucket.blog_assets.name
}
