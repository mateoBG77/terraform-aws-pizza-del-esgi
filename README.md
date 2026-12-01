# terraform-aws-pizza-del-esgi

Pile web de l'équipe : Security Groups, Launch Template, ALB, target group, listener, ASG, et le script d'amorçage `bootstrap.sh`.
Aucun bloc provider : l'environnement appelant le configure.

## Appel

```hcl
module "web" {
  source = "git::https://github.com/mateoBG77/terraform-aws-pizza-del-esgi.git?ref=v1.0.3"

  environment           = var.environment
  secret_parameter_name = aws_ssm_parameter.db_password.name

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.public_subnets

  ami_id        = data.aws_ami.debian.id
  instance_type = var.instance_type
}
```

## Entrées

| Nom | Obligatoire | Défaut | Rôle |
|---|---|---|---|
| `environment` | oui | — | `dev` ou `prod` |
| `secret_parameter_name` | oui | — | Chemin du paramètre SecureString lu au démarrage (commence par `/`) |
| `vpc_id` | oui | — | VPC de l'environnement |
| `subnet_ids` | oui | — | Au moins 2 subnets, dans 2 zones |
| `ami_id` | oui | — | AMI des instances (Debian 12) |
| `instance_type` | non | `t3.micro` | Type des instances |
| `instance_profile_name` | non | `LabInstanceProfile` | Profil IAM des instances |
| `min_size` | non | `2` | Au moins 2 |
| `max_size` | non | `4` | — |
| `project` | non | `pizza-del-esgi` | Préfixe des noms |

## Sorties

`alb_dns_name`, `target_group_arn`, `asg_name`

## Amorçage

`bootstrap.sh` est passé par `templatefile` avec `environment` et `secret_parameter_name`. Il installe nginx, lit le secret (5 essais, la valeur part dans `/dev/null`, une éventuelle erreur dans `/var/log/pizza-secret.log`), publie une page qui affiche l'environnement, l'identifiant de l'instance et « Secret charge : oui », puis installe un timer systemd qui revérifie le secret chaque minute et met la page à jour. La valeur du secret n'est jamais affichée.

## Mise à jour des instances

Le Learner Lab refuse `instance_refresh` (`autoscaling:StartInstanceRefresh`). Le nom de l'ASG contient donc la version du Launch Template : une nouvelle version crée un nouvel ASG (`create_before_destroy`), et l'ancien n'est détruit qu'une fois les nouvelles instances saines derrière l'ALB (`wait_for_elb_capacity`).

## Versions

| Version | Contenu |
|---|---|
| `v1.0.4` | Menu : ajout de la Calzone (changement visible pour la démonstration) |
| `v1.0.3` | Secret revérifié chaque minute (timer systemd) : une instance lancée pendant une coupure du lab se corrige seule |
| `v1.0.2` | ASG remplacé à chaque version du Launch Template, sans `instance_refresh` (refusé par le lab) |
| `v1.0.1` | `bootstrap.sh` : secret lu avec 5 essais, identifiant d'instance sur la page ; justifications checkov. **Ne pas utiliser** : l'apply échoue sur `instance_refresh` |
| `v1.0.0` | Première pile complète (SG, Launch Template IMDSv2, ALB, target group, listener, ASG), entrée `secret_parameter_name` obligatoire |
| `v0.2.0` | Contrat d'interface (entrées, sorties), pas encore de ressource |
| `v0.1.0` | Ne pas utiliser : ancien squelette (erreur de tag) |
