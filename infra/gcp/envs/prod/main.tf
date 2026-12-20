# Production: deployed only by the `deploy` workflow's manual dispatch through the
# protected GitHub environment `production`, from `main`, with an image tag that already
# ran on staging (immutable promotion: prod never builds). Same modules as staging,
# larger sizing, longer backup retention, Cloud Run deletion protection on.

locals {
  env         = "production"
  name_prefix = "cc-prod"
  labels = {
    app         = "control-contable"
    environment = local.env
    managed-by  = "terraform"
  }
}

module "project" {
  source         = "../../modules/project"
  project_id     = var.project_id
  extra_services = var.extra_services
  alert_email    = var.alert_email
}

module "network" {
  source      = "../../modules/network"
  project_id  = var.project_id
  region      = var.region
  name_prefix = local.name_prefix

  depends_on = [module.project]
}

module "database" {
  source                      = "../../modules/database"
  project_id                  = var.project_id
  region                      = var.region
  instance_name               = "${local.name_prefix}-pg"
  tier                        = var.db_tier
  availability_type           = var.db_availability_type
  disk_size_gb                = var.db_disk_size_gb
  retained_backups            = 30
  pitr_days                   = 7
  enable_public_ip            = var.db_bootstrap_public_ip
  network_id                  = module.network.network_id
  private_services_connection = module.network.private_services_connection
  labels                      = local.labels
}

module "app" {
  source              = "../../modules/app"
  project_id          = var.project_id
  region              = var.region
  name_prefix         = local.name_prefix
  app_env             = local.env
  create_workloads    = var.create_workloads
  deletion_protection = true
  network_name        = module.network.network_name
  subnet_name         = module.network.run_subnet_name
  api_min_instances   = var.api_min_instances
  api_max_instances   = var.api_max_instances
  worker_instances    = 1
  fcm_project_id      = var.fcm_project_id
  db_server_ca_cert   = module.database.server_ca_cert
  labels              = local.labels

  ai_enabled                  = var.ai_enabled
  ai_settings                 = var.ai_settings
  alert_notification_channels = module.project.notification_channel_ids

  depends_on = [module.project]
}

module "ci" {
  source                     = "../../modules/ci"
  project_id                 = var.project_id
  region                     = var.region
  name_prefix                = local.name_prefix
  github_repository          = var.github_repository
  github_repository_id       = var.github_repository_id
  github_repository_owner_id = var.github_repository_owner_id
  github_environment         = local.env
  github_ref                 = "refs/heads/main"
  runtime_service_accounts   = module.app.service_accounts
  create_registry            = false
  labels                     = local.labels

  depends_on = [module.project]
}

# Production pulls the images staging built: its Cloud Run service agent reads the
# staging repository. Applying this needs the operator to hold IAM admin on that
# repository too (the owner does).
data "google_project" "this" {
  project_id = var.project_id
}

resource "google_artifact_registry_repository_iam_member" "prod_pulls_staging_images" {
  project    = var.registry_project_id
  location   = var.region
  repository = var.registry_repository_id
  role       = "roles/artifactregistry.reader"
  member     = "serviceAccount:service-${data.google_project.this.number}@serverless-robot-prod.iam.gserviceaccount.com"

  depends_on = [module.project]
}

# The production deployer resolves image digests, verifies their build attestations
# against them, and tags promoted images prod-<sha> (REL-09 F6, F10) in the staging
# repository. REL-09 N1: it holds the custom promoter role that staging's modules/ci
# creates (read images + tags.create only; no push, no delete), so apply staging first.
resource "google_artifact_registry_repository_iam_member" "prod_deployer_promotes" {
  project    = var.registry_project_id
  location   = var.region
  repository = var.registry_repository_id
  role       = "projects/${var.registry_project_id}/roles/${var.registry_promoter_role_id}"
  member     = "serviceAccount:${module.ci.deployer_service_account}"
}

# REL-09 I5: the production deploy re-checks the scan results of the promoted digests
# (new CVEs appear after the staging run). Occurrences live in the registry project.
resource "google_project_iam_member" "prod_deployer_reads_scans" {
  project = var.registry_project_id
  role    = "roles/containeranalysis.occurrences.viewer"
  member  = "serviceAccount:${module.ci.deployer_service_account}"
}
