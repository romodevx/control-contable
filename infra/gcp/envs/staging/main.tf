# Staging: scales to zero, smallest database tier, auto-deployed from `dev` once the
# GitHub variable DEPLOY_ENABLED is 'true'. It also owns the Artifact Registry
# repository: images are built once here and production deploys the same digests.

locals {
  env         = "staging"
  name_prefix = "cc-staging"
  labels = {
    app         = "control-contable"
    environment = local.env
    managed-by  = "terraform"
  }
}

module "project" {
  source                    = "../../modules/project"
  project_id                = var.project_id
  extra_services            = var.extra_services
  alert_email               = var.alert_email
  enable_container_scanning = var.enable_container_scanning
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
  availability_type           = "ZONAL"
  disk_size_gb                = var.db_disk_size_gb
  retained_backups            = 7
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
  deletion_protection = false
  network_name        = module.network.network_name
  subnet_name         = module.network.run_subnet_name
  api_min_instances   = 0
  api_max_instances   = 2
  worker_instances    = var.worker_instances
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
  github_ref                 = "refs/heads/dev"
  runtime_service_accounts   = module.app.service_accounts
  create_registry            = true
  labels                     = local.labels

  depends_on = [module.project]
}
