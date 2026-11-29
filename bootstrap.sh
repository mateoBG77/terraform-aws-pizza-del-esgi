#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

echo "Demarrage du bootstrap Pizza del ESGI"

# 1. Installation des dependances
apt-get update -y
apt-get install -y nginx awscli curl

# 2. Recuperation de la region AWS avec IMDSv2
TOKEN=$(curl -fsS -X PUT \
  "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
REGION=$(curl -fsS \
  -H "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/placement/region")

# 3. Verification de la lecture du secret (la valeur n'est jamais affichee)
SECRET_CHARGE="non"
if aws ssm get-parameter \
  --region "$REGION" \
  --name "${secret_parameter_name}" \
  --with-decryption \
  --query 'Parameter.Value' \
  --output text > /dev/null 2>&1; then
  SECRET_CHARGE="oui"
fi

# 4. Creation de la page web
cat > /var/www/html/index.html <<EOF
<!doctype html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <title>Pizza del ESGI - ${environment}</title>
</head>
<body>
  <h1>Pizza del ESGI</h1>
  <p>Environnement : <strong>${environment}</strong></p>
  <p>Secret charge : <strong>$SECRET_CHARGE</strong></p>
  <h2>Menu</h2>
  <ul>
    <li>Margherita</li>
    <li>Regina</li>
    <li>Quatre fromages</li>
  </ul>
</body>
</html>
EOF
chmod 644 /var/www/html/index.html

# 5. Demarrage de Nginx : le site repond avant l'installation de SSM
systemctl enable --now nginx

# 6. Agent SSM (extension) : non bloquant pour le site
ARCH=$(dpkg --print-architecture)
case "$ARCH" in
  amd64) SSM_PACKAGE="debian_amd64" ;;
  arm64) SSM_PACKAGE="debian_arm64" ;;
  *)     SSM_PACKAGE="" ;;
esac

if [ -z "$SSM_PACKAGE" ]; then
  echo "ERREUR : architecture non prise en charge pour l'agent SSM : $ARCH"
elif dpkg -s amazon-ssm-agent > /dev/null 2>&1; then
  echo "Agent SSM deja installe"
  systemctl enable --now amazon-ssm-agent || echo "ERREUR : demarrage agent SSM"
elif curl -fsS -o /tmp/amazon-ssm-agent.deb \
       "https://s3.$REGION.amazonaws.com/amazon-ssm-$REGION/latest/$SSM_PACKAGE/amazon-ssm-agent.deb" \
     && dpkg -i /tmp/amazon-ssm-agent.deb \
     && systemctl enable --now amazon-ssm-agent; then
  echo "Agent SSM installe et demarre"
else
  echo "ERREUR : installation de l'agent SSM"
fi

echo "Bootstrap Pizza del ESGI termine."