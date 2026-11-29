#!/bin/bash
# Amorçage des serveurs web Pizza del ESGI (passé par templatefile depuis le module)
set -eu

apt-get update -y
apt-get install -y nginx awscli

TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region)

if aws ssm get-parameter --region "$REGION" --name "${secret_parameter_name}" --with-decryption > /dev/null 2>&1; then
  SECRET_CHARGE="oui"
else
  SECRET_CHARGE="non"
fi

cat > /var/www/html/index.html <<EOF
<!doctype html>
<html lang="fr">
<head><meta charset="utf-8"><title>Pizza del ESGI - ${environment}</title></head>
<body>
  <h1>Pizza del ESGI</h1>
  <p>Environnement : <strong>${environment}</strong></p>
  <p>Secret chargé : <strong>$SECRET_CHARGE</strong></p>
  <h2>Menu</h2>
  <ul>
    <li>Margherita</li>
    <li>Regina</li>
    <li>Quatre fromages</li>
  </ul>
</body>
</html>
EOF

systemctl enable --now nginx
