# ------------------------------------------------------------------
# Lab 13: Zero-Disk Secret Manager + Cloud SQL + GCS Bloghost Stack
# ------------------------------------------------------------------
# ------------------------------------------------------------------------------
# Enable Required APIs
# ------------------------------------------------------------------------------
locals {
  lab_apis = [
    "compute.googleapis.com",
    "storage.googleapis.com",
    "secretmanager.googleapis.com",
    "sqladmin.googleapis.com",
    "iam.googleapis.com",
  ]
}

resource "google_project_service" "apis" {
  for_each           = toset(local.lab_apis)
  project            = var.project_id
  service            = each.value
  disable_on_destroy = false
}


# 1. Generate a strong DB password (never hardcoded in .tf)
resource "random_password" "blog_db_password" {
    length = 20
    special = true
}

# 2. Secret Manager: Store the generated password
resource "google_secret_manager_secret" "blog_db_password" {
    secret_id = "blog-db-password"

    replication {
        auto {}
    }

    depends_on = [google_project_service.apis]
}

resource "google_secret_manager_secret_version" "blog_db_password_v1" {
    secret = google_secret_manager_secret.blog_db_password.id
    secret_data = random_password.blog_db_password.result
}

# 3. Dedicated least-privilege Service Account for bloghost
resource "google_service_account" "bloghost_sa" {
    account_id = "bloghost-app-sa"
    display_name = "Bloghost Runtime Service Account"
}

resource "google_secret_manager_secret_iam_member" "bloghost_secret_accessor" {
    secret_id = google_secret_manager_secret.blog_db_password.id
    role = "roles/secretmanager.secretAccessor"
    member = "serviceAccount:${google_service_account.bloghost_sa.email}"
}

# 4. GCS Bucket for static blog assets (Uniform Bucket-Level Access)
resource "google_storage_bucket" "blog_assets" {
    name = var.project_id
    location = var.region
    uniform_bucket_level_access = true
    force_destroy = true
}

resource "google_storage_bucket_iam_member" "blog_assets_public_read" {
    bucket = google_storage_bucket.blog_assets.name
    role = "roles/storage.objectViewer"
    member = "allUsers"
}

# 5. Dedicated VPC & Subnet (Private Google Access enabled)
resource "google_compute_network" "blog_vpc" {
    name = "${local.lab_prefix}-vpc"
    auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "blog_subnet" {
    name = "${local.lab_prefix}-subnet"
    ip_cidr_range = "10.13.0.0/24"
    region = var.region
    network = google_compute_network.blog_vpc.id
    private_ip_google_access = true
}

# 6. Cloud SQL MySQL instance & user
resource "google_sql_database_instance" "blog_db" {
    name = "${local.lab_prefix}-mysql"
    database_version = "MYSQL_8_0"
    region = var.region

    deletion_protection = false

    settings {
        tier = "db-f1-micro"

        ip_configuration {
            ipv4_enabled = true
        }
    }

    depends_on = [google_project_service.apis]
}

resource "google_sql_user" "blog_db_user" {
    name = "blogdbuser"
    instance = google_sql_database_instance.blog_db.name
    host = "%"
    password = random_password.blog_db_password.result
}

resource "google_storage_bucket_object" "blog_banner" {
  name         = "my-excellent-blog.png"
  bucket       = google_storage_bucket.blog_assets.name
  source       = "${path.module}/assets/my-excellent-blog.png"
  content_type = "image/png"
}
