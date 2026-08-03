output "subnet_id" {
  value = var.subnet_id
}
output "my_ip_address" {
  value = aws_instance.myapp-server.public_ip
}
output "instance_type" {
  value = aws_instance.myapp-server.instance_type
}

output "aws_ami_id" {
  value = data.aws_ami.latest-amazon-linux-image.id
}