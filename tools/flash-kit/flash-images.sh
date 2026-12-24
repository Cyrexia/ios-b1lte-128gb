#!/bin/bash
# flash-images.sh — Flashe boot.img, system.img et userdata.img dans les partitions existantes
# Téléphone cible : Galaxy S10 SM-G973F, série <SERIAL>, en TWRP
# ⚠️ Écriture réelle sur les partitions. Gardes obligatoires avant chaque écriture.
# Images : $B2L_IMAGES_DIR (défaut : images/ à côté de ce script).
# Taille de userdata : B2L_USERDATA_BYTES (config/local/env), sinon celle du S10 512 Go.

set -euo pipefail

adb="${ADB:-$HOME/Developer/android/platform-tools/adb}${B2L_SERIAL:+ -s $B2L_SERIAL}"
KIT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$KIT_DIR/../.." && pwd)"
IMAGES_DIR="${B2L_IMAGES_DIR:-$KIT_DIR/images}"
USERDATA_BYTES="${B2L_USERDATA_BYTES:-499641200640}"

echo "=== Flash des images iOS (flash-images.sh) ==="
echo ""

# 1. Vérification préalable du téléphone
STATE=$($adb get-state 2>/dev/null </dev/null || echo "unknown")
if [ "$STATE" != "recovery" ]; then
  echo "ERREUR : téléphone pas en TWRP. État : $STATE"
  exit 1
fi
MODEL=$($adb shell getprop ro.boot.em.model 2>/dev/null </dev/null | tr -d '\r')
if [ "$MODEL" != "SM-G973F" ]; then
  echo "ERREUR : modèle inattendu ($MODEL)"
  exit 1
fi
PHONE_UID=$($adb shell id -u 2>/dev/null </dev/null | tr -d '\r')
if [ "$PHONE_UID" != "0" ]; then
  echo "ERREUR : pas root (uid=$PHONE_UID)"
  exit 1
fi
echo "Téléphone vérifié : TWRP root, SM-G973F"
echo ""

file_size() { wc -c < "$1" | tr -d " "; }   # macOS et Linux

# 2. Vérifier que les images existent
for img in boot.img system.img userdata.img; do
  if [ ! -f "$IMAGES_DIR/$img" ]; then
    echo "ERREUR : $IMAGES_DIR/$img introuvable."
    echo "   Génère l'image avec la chaîne de build, puis place-la ici."
    exit 1
  fi
  echo "Trouvé : $img ($(file_size "$IMAGES_DIR/$img") octets)"
done

# 3. Fonction de garde pour une écriture sur une partition (blk = chemin complet /dev/block/sdXN)
guard_write() {
  local name=$1 blk=$2 expected_size=$3
  local dev actual mounted
  dev=$($adb shell readlink -f /dev/block/by-name/$name 2>/dev/null </dev/null | tr -d '\r')
  if [ "$dev" != "$blk" ]; then
    echo "  GARDE ÉCHEC : $name -> $dev (attendu $blk)"
    return 1
  fi
  actual=$($adb shell blockdev --getsize64 $dev 2>/dev/null </dev/null | tr -d '\r')
  if [ "$actual" != "$expected_size" ]; then
    echo "  GARDE ÉCHEC : taille $name = $actual (attendu $expected_size)"
    return 1
  fi
  mounted=$($adb shell "grep -q '^$dev ' /proc/mounts && echo oui || echo non" </dev/null 2>/dev/null | tr -d '\r')
  if [ "$mounted" = "oui" ]; then
    echo "  GARDE ÉCHEC : $name est monté"
    return 1
  fi
  return 0
}

# 4. Flash d'une image avec readback SHA-256
flash_one() {
  local name=$1 blk=/dev/block/$2 expected_size=$3 img=$4
  local img_size
  echo "=== Flash de $name ($blk) ==="
  if ! guard_write "$name" "$blk" "$expected_size"; then
    echo "  ABANDON : garde échouée pour $name"
    return 1
  fi
  img_size=$(file_size "$img")
  if [ "$img_size" -gt "$expected_size" ]; then
    echo "  ABANDON : $img ($img_size octets) plus grand que la partition ($expected_size)"
    return 1
  fi

  # Hash hôte
  HOST_HASH=$(shasum -a 256 "$img" | cut -d' ' -f1)
  echo "  Hash hôte : $HOST_HASH"

  # Push vers /tmp sur le téléphone
  $adb push "$img" /tmp/b1l-flash.img </dev/null
  PUSH_HASH=$($adb shell sha256sum /tmp/b1l-flash.img </dev/null | cut -d' ' -f1)
  echo "  Hash après push : $PUSH_HASH"
  if [ "$PUSH_HASH" != "$HOST_HASH" ]; then
    echo "  ERREUR : hash différent après push"
    $adb shell rm -f /tmp/b1l-flash.img </dev/null
    return 1
  fi

  # Écriture dd
  echo "  Écriture dd vers $blk..."
  $adb shell "dd if=/tmp/b1l-flash.img of=$blk bs=4096 conv=fsync && sync && rm -f /tmp/b1l-flash.img" </dev/null

  # Readback + comparaison (exactement les octets de l'image)
  echo "  Readback et vérification SHA-256..."
  READBACK_HASH=$($adb shell "echo 3 > /proc/sys/vm/drop_caches; head -c $img_size $blk | sha256sum" </dev/null | cut -d' ' -f1)
  echo "  Hash relu : $READBACK_HASH"
  if [ "$READBACK_HASH" = "$HOST_HASH" ]; then
    echo "  OK : $name écrit et vérifié (BOOT/SYSTEM/USERDATA-OK)"
  else
    echo "  ERREUR CRITIQUE : readback échoué pour $name !"
    return 1
  fi
  echo ""
}

# 5. Flash boot (sda14, 57 671 680 octets)
flash_one "boot" "sda14" 57671680 "$IMAGES_DIR/boot.img"

# 6. Flash system (sda25, 7 340 032 000 octets) — grosse image, utiliser chunks si > 5 Gio
# Ici on tente dd direct ; si le téléphone stalle, utiliser flash-chunked.sh à la place.
flash_one "system" "sda25" 7340032000 "$IMAGES_DIR/system.img"

# 7. Flash userdata (sda34, $USERDATA_BYTES octets) — TRÈS grosse partition
# Utiliser tools/host/flash-chunked.sh pour les gros volumes.
echo "=== Flash de userdata (sda34) ==="
echo "ATTENTION : userdata fait ~$((USERDATA_BYTES / 1024 / 1024 / 1024)) Gio. Utilise tools/host/flash-chunked.sh pour une écriture par chunks vérifiés."
echo "Exemple (B2L_SERIAL doit être défini) :"
echo "  bash $REPO_DIR/tools/host/flash-chunked.sh $IMAGES_DIR/userdata.img userdata /dev/block/sda34 $USERDATA_BYTES"
echo ""
echo "Si tu veux quand même tenter un dd direct (déconseillé pour une si grosse image) :"
echo "  flash_one userdata sda34 $USERDATA_BYTES $IMAGES_DIR/userdata.img"

echo ""
echo "=== Flash terminé ==="
echo "Redémarre le téléphone avec : adb reboot"
