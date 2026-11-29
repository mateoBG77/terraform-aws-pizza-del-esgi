
output "alb_dns_name" {
  description = "Nom DNS public de l'Application Load Balancer."
  value       = aws_lb.web.dns_name
}

output "target_group_arn" {
  description = "ARN du Target Group des instances web."
  value       = aws_lb_target_group.web.arn
}

output "asg_name" {
  description = "Nom de l'Auto Scaling Group des instances web."
  value       = aws_autoscaling_group.web.name
}
