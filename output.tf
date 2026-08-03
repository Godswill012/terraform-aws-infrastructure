output "vpc_id" {
  value = aws_vpc.myapp-vpc.id
}
output "aws_ami_id" {
  value = module.myapp-server.aws_ami_id
}
output "instance_type" {
  value = module.myapp-server.instance_type
}
output "my_ip_address" {
  value = module.myapp-server.my_ip_address
}