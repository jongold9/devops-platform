module "network" {
  source = "./modules/network"

  name       = var.name
  admin_cidr = var.admin_cidr
}

module "node" {
  source = "./modules/node"

  name              = var.name
  instance_type     = var.instance_type
  subnet_id         = module.network.subnet_id
  security_group_id = module.network.security_group_id
  ssh_public_key    = var.ssh_public_key
}
