
locals {
  name_prefix = "${var.project}-${var.environment}"

  alb_name          = substr("${var.project}-${var.environment}-alb", 0, 32)
  target_group_name = substr("${var.project}-${var.environment}-tg", 0, 32)

  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}

# 1. SECURITY GROUPS

resource "aws_security_group" "alb" {
  name_prefix = "${local.name_prefix}-alb-"
  description = "Security Group ALB"
  vpc_id      = var.vpc_id

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-alb-sg"
  })
}

resource "aws_security_group" "web" {
  name_prefix = "${local.name_prefix}-web-"
  description = "Security Group des instances web"
  vpc_id      = var.vpc_id

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-web-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  #checkov:skip=CKV_AWS_260:ALB public, seule porte d entree du site ; les instances ne sont joignables que depuis le SG de l ALB
  security_group_id = aws_security_group.alb.id
  description       = "HTTP depuis Internet"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP vers le SG web"
  referenced_security_group_id = aws_security_group.web.id
  from_port                    = 80
  to_port                      = 80
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "web_from_alb" {
  #checkov:skip=CKV_AWS_260:faux positif, la source est le SG de l ALB (referenced_security_group_id), pas 0.0.0.0/0
  security_group_id            = aws_security_group.web.id
  description                  = "HTTP uniquement depuis le SG ALB"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 80
  to_port                      = 80
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "web_http" {
  security_group_id = aws_security_group.web.id
  description       = "HTTP pour installation des paquets"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "web_https" {
  security_group_id = aws_security_group.web.id
  description       = "HTTPS pour SSM et les services AWS"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 443
  to_port           = 443
  ip_protocol       = "tcp"
}

# 2. LAUNCH TEMPLATE

resource "aws_launch_template" "web" {
  name_prefix = "${local.name_prefix}-web-"
  description = "Launch Template des instances web Pizza del ESGI"

  image_id      = var.ami_id
  instance_type = var.instance_type

  iam_instance_profile {
    name = var.instance_profile_name
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  vpc_security_group_ids = [
    aws_security_group.web.id
  ]

  user_data = base64encode(
    templatefile("${path.module}/bootstrap.sh", {
      environment           = var.environment
      secret_parameter_name = var.secret_parameter_name
    })
  )

  tag_specifications {
    resource_type = "instance"

    tags = merge(local.common_tags, {
      Name = "${local.name_prefix}-web"
    })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = local.common_tags
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-web-lt"
  })
}

# 3. APPLICATION LOAD BALANCER

resource "aws_lb" "web" {
  #checkov:skip=CKV_AWS_150:lab detruit chaque soir par terraform destroy ; la protection bloquerait la destruction
  #checkov:skip=CKV_AWS_91:logs d acces ALB = bucket S3 en plus, hors perimetre d une page statique
  #checkov:skip=CKV2_AWS_20:pas de HTTPS sans domaine ni certificat valide dans le lab (voir SECURITE.md)
  #checkov:skip=CKV2_AWS_28:WAF payant, hors budget du Learner Lab pour une page statique sans donnees
  name               = local.alb_name
  internal           = false
  load_balancer_type = "application"

  security_groups = [
    aws_security_group.alb.id
  ]

  subnets = var.subnet_ids

  drop_invalid_header_fields = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-alb"
  })
}

# 4. TARGET GROUP

resource "aws_lb_target_group" "web" {
  #checkov:skip=CKV_AWS_378:HTTP entre l ALB et les instances, dans le VPC ; pas de certificat sur les instances
  name        = local.target_group_name
  port        = 80
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "instance"

  deregistration_delay = 30

  health_check {
    enabled             = true
    protocol            = "HTTP"
    path                = "/"
    port                = "traffic-port"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-web-tg"
  })
}

# 5. LISTENER HTTP

resource "aws_lb_listener" "web" {
  #checkov:skip=CKV_AWS_2:pas de domaine ni de certificat valide dans le lab, seul HTTP est possible ; la page ne transporte aucune donnee sensible
  #checkov:skip=CKV_AWS_103:aucun listener TLS (HTTP seulement), contrôle sans objet
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

# 6. AUTO SCALING GROUP

resource "aws_autoscaling_group" "web" {
  # Le Learner Lab refuse autoscaling:StartInstanceRefresh (instance_refresh).
  # A la place : le nom contient la version du Launch Template. Une nouvelle
  # version cree un nouvel ASG (create_before_destroy) ; l'ancien n'est detruit
  # qu'une fois les nouvelles instances saines derriere l'ALB (wait_for_elb_capacity).
  name = "${local.name_prefix}-web-asg-v${aws_launch_template.web.latest_version}"

  min_size         = var.min_size
  max_size         = var.max_size
  desired_capacity = var.min_size

  vpc_zone_identifier = var.subnet_ids

  health_check_type         = "ELB"
  health_check_grace_period = 180
  wait_for_elb_capacity     = var.min_size

  target_group_arns = [
    aws_lb_target_group.web.arn
  ]

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  dynamic "tag" {
    for_each = merge(local.common_tags, {
      Name = "${local.name_prefix}-web"
    })

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_lb_listener.web
  ]
}
