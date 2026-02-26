output "node_private_ips" {
  value       = aws_instance.node[*].private_ip
  description = "Private IPs of Aerospike nodes"
}

output "aql_examples" {
  value = [for ip in aws_instance.node[*].private_ip : "aql -h ${ip} -p ${var.aerospike_service_port}"]
}

output "ssm_connect_commands" {
  value = [for inst in aws_instance.node : "aws ssm start-session --target ${inst.id} --region ${var.region}"]
}
