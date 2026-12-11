# geo-iptables

Blocage IPv4 entrant par pays avec `ipset` et `iptables`, y compris la chaîne `DOCKER-USER`.

## Installation

```bash
sudo apt install curl iptables ipset
```

## Usage

```bash
echo "203.0.113.5" > whitelist.txt   # remplacer par votre IP
sudo ./geoblock.sh -w whitelist.txt -a cn ru
```

| Option | Rôle |
|---|---|
| `-w fichier` | IP/CIDR à ne jamais bloquer |
| `-a` | Appliquer (sinon, génération seule) |
| `-o dossier` | Sortie (défaut `geoblock-out`) |

Fichiers générés : `blocklist_ipv4.txt`, `geoblock.ipset`, `apply.sh`.

Retirer le blocage : `sudo ./geoblock-out/apply.sh remove`

## À savoir

- IPv6 n'est **pas** filtré.
- Les règles sont perdues au redémarrage : relancer après Docker et le pare-feu.
- Garder un accès console de secours.

Source des plages : [ipverse/country-ip-blocks](https://github.com/ipverse/country-ip-blocks)
