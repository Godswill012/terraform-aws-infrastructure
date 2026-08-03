provider "aws" {
  region     = "us-east-2"
}

resource "aws_vpc" "myapp-vpc" {
  cidr_block = var.vpc_cidr_block
  tags = {
    Name = "${var.env_prefix}_vpc"
    env  = var.env_prefix
  }
}

module "myapp-subnet" {
    source               = "./modules/subnets"
    subnet_cidr_block    = var.subnet_cidr_block
    avail_zone           = var.avail_zone
    env_prefix           = var.env_prefix
    vpc_id               = aws_vpc.myapp-vpc.id
    cidr_block           = var.cidr_block
    public_key_location  = var.public_key_location
    instance_type        = var.instance_type
    my_ip_address        = var.my_ip_address
}

module "myapp-server" {
    source               = "./modules/webserver"
    vpc_id               = aws_vpc.myapp-vpc.id
    cidr_block           = var.cidr_block
    env_prefix           = var.env_prefix
    public_key_location  = var.public_key_location
    instance_type        = var.instance_type
    subnet_id            = module.myapp-subnet.subnet.id
    avail_zone           = var.avail_zone
    image_name           = var.image_name
}












