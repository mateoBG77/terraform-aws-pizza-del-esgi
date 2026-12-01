#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
# cloud-init peut lancer le script sans HOME : la CLI AWS en a besoin pour sa configuration
export HOME=/root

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
INSTANCE_ID=$(curl -fsS \
  -H "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/instance-id")

# 3. Verification de la lecture du secret (la valeur n'est jamais affichee)
# La valeur (stdout) part dans /dev/null ; seul le message d'erreur eventuel
# (stderr, sans la valeur) est garde dans /var/log/pizza-secret.log.
# 5 essais espaces de 5 s : le profil IAM peut mettre quelques secondes a etre pret.
SECRET_CHARGE="non"
for essai in 1 2 3 4 5; do
  if aws ssm get-parameter \
    --region "$REGION" \
    --name "${secret_parameter_name}" \
    --with-decryption \
    --query 'Parameter.Value' \
    --output text > /dev/null 2>> /var/log/pizza-secret.log; then
    SECRET_CHARGE="oui"
    break
  fi
  echo "essai $essai en echec" >> /var/log/pizza-secret.log
  sleep 5
done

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
  <p>Instance : <strong>$INSTANCE_ID</strong></p>
  <p>Secret charge : <strong>$SECRET_CHARGE</strong></p>
  <h2>Menu</h2>
  <ul>
    <li>Margherita</li>
    <li>Regina</li>
    <li>Quatre fromages</li>
    <li>Calzone</li>
  </ul>
</body>
</html>
EOF
chmod 644 /var/www/html/index.html

# 5. Demarrage de Nginx : le site repond avant l'installation de SSM
systemctl enable --now nginx

# 5 bis. Reverification du secret toutes les minutes (systemd timer).
# Une instance lancee pendant une coupure du lab (identifiants refuses) passe
# ensuite a "oui" toute seule ; la page reflete toujours l'etat reel.
# La valeur part dans /dev/null, seule une erreur eventuelle va dans le journal.
cat > /usr/local/bin/pizza-secret.sh <<SCRIPT
#!/bin/bash
export HOME=/root
if aws ssm get-parameter --region $REGION --name "${secret_parameter_name}" \
  --with-decryption --query 'Parameter.Value' --output text \
  > /dev/null 2>> /var/log/pizza-secret.log; then
  sed -i 's#Secret charge : <strong>non</strong>#Secret charge : <strong>oui</strong>#' /var/www/html/index.html
else
  sed -i 's#Secret charge : <strong>oui</strong>#Secret charge : <strong>non</strong>#' /var/www/html/index.html
fi
SCRIPT
chmod 755 /usr/local/bin/pizza-secret.sh

cat > /etc/systemd/system/pizza-secret.service <<UNIT
[Unit]
Description=Pizza del ESGI : verification de la lecture du secret

[Service]
Type=oneshot
ExecStart=/usr/local/bin/pizza-secret.sh
UNIT

cat > /etc/systemd/system/pizza-secret.timer <<UNIT
[Unit]
Description=Pizza del ESGI : verification du secret chaque minute

[Timer]
OnBootSec=30
OnUnitActiveSec=60

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable --now pizza-secret.timer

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