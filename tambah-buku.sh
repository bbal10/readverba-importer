#!/usr/bin/env bash
# Mengisi katalog Readverba sampai jumlah tertentu (bawaan 1000) dengan buku
# Project Gutenberg yang belum ada: rekomendasi dulu, lalu terpopuler. Dijalankan di VPS database.
#
#   bash importer/tambah-buku.sh            # sampai 1000 buku
#   bash importer/tambah-buku.sh 2000       # sampai 2000 buku
#   bash importer/tambah-buku.sh 1000 --env ~/readverba-import.env --ya
#
# Butuh DATABASE_URL, R2_ACCOUNT_ID (atau R2_ENDPOINT), R2_BUCKET, R2_ACCESS_KEY_ID
# dan R2_SECRET_ACCESS_KEY, dari lingkungan atau dari berkas --env.
# Berkas kerja ada di PG_DIR (bawaan ~/pg). Aman dihentikan dan dijalankan ulang.
set -euo pipefail

target=1000
env_file=""
yes=0
while [ $# -gt 0 ]; do
  case "$1" in
    --env) env_file="$2"; shift 2 ;;
    --ya|-y) yes=1; shift ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *[!0-9]*|"") echo "Tidak dikenal: $1 (lihat --help)" >&2; exit 2 ;;
    *) target="$1"; shift ;;
  esac
done

if [ -n "$env_file" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$env_file"
  set +a
fi

missing=()
for name in DATABASE_URL R2_BUCKET R2_ACCESS_KEY_ID R2_SECRET_ACCESS_KEY; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
[ -n "${R2_ACCOUNT_ID:-}${R2_ENDPOINT:-}" ] || missing+=("R2_ACCOUNT_ID")
if [ ${#missing[@]} -gt 0 ]; then
  echo "Belum diisi: ${missing[*]}" >&2
  exit 1
fi
for tool in node npm rsync curl tar bzip2; do
  command -v "$tool" >/dev/null || { echo "Perlu $tool" >&2; exit 1; }
done
node_major=$(node -p 'process.versions.node.split(".")[0]')
[ "$node_major" -ge 22 ] || { echo "Perlu Node 22 atau lebih baru (ada $(node -v))" >&2; exit 1; }

# Di repo: readverba/importer/. Dalam paket mandiri (importer/paket.sh): di samping run.mjs.
here="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$here/run.mjs" ]; then
  cd "$here"
  run=(node --max-old-space-size=4096 run.mjs)
else
  cd "$here/.."
  run=(node --max-old-space-size=4096 --import tsx importer/run.ts)
fi
work="${PG_DIR:-$HOME/pg}"
rdf_url="${RDF_URL:-https://www.gutenberg.org/cache/epub/feeds/rdf-files.tar.bz2}"
mirror="${GUTENBERG_RSYNC:-rsync://gutenberg.pglaf.org/gutenberg-epub/}"
mkdir -p "$work/rdf" "$work/epub"

if [ ! -d node_modules ]; then
  if [ -f package-lock.json ]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund --omit=dev; fi
fi

# Feed RDF memuat judul, penulis, status hak cipta, dan jumlah unduhan tiap buku.
# Diunduh ulang bila sudah lebih dari 7 hari.
if [ -z "$(find "$work" -maxdepth 1 -name rdf-files.tar.bz2 -mtime -7 2>/dev/null)" ]; then
  echo "Mengunduh feed RDF Gutenberg..."
  curl -fL --retry 3 -o "$work/rdf-files.tar.bz2.part" "$rdf_url"
  mv "$work/rdf-files.tar.bz2.part" "$work/rdf-files.tar.bz2"
  rm -rf "$work/rdf" && mkdir -p "$work/rdf"
  tar -xjf "$work/rdf-files.tar.bz2" -C "$work/rdf" --strip-components=2
fi

importer() { "${run[@]}" --rdf "$work/rdf" "$@"; }

asked=0
for round in 1 2 3; do
  # Daftar buku yang akan masuk, dengan cadangan 20% untuk yang gagal.
  importer --total "$target" --list --failures "$work/failures-list.jsonl" > "$work/ids.txt"
  count=$(grep -c . "$work/ids.txt" || true)
  if [ "$count" -eq 0 ]; then
    echo "Selesai: katalog berisi sedikitnya $target buku."
    exit 0
  fi

  if [ "$asked" -eq 0 ] && [ "$yes" -eq 0 ]; then
    echo
    echo "Buku akan ditulis ke R2 '$R2_BUCKET' dan ke database di DATABASE_URL."
    read -r -p "Lanjut? (y/N) " answer
    case "$answer" in y|Y|ya|Ya) ;; *) echo "Dibatalkan."; exit 1 ;; esac
  fi
  asked=1

  echo "Putaran $round: mengunduh EPUB untuk $count buku..."
  # 23 dan 24 berarti sebagian nomor tidak punya EPUB; pengimpor melewatinya.
  rsync -am -r --partial --files-from="$work/ids.txt" \
    --include='*/' --include='pg[0-9]*.epub' --exclude='*' "$mirror" "$work/epub/" || {
    code=$?
    [ "$code" -eq 23 ] || [ "$code" -eq 24 ] || exit "$code"
  }

  echo "Putaran $round: mengimpor..."
  importer --epubs "$work/epub" --total "$target" --failures "$work/failures.jsonl"
done

importer --total "$target" --list --failures "$work/failures-list.jsonl" > "$work/ids.txt"
if [ -s "$work/ids.txt" ]; then
  echo "Setelah 3 putaran katalog belum mencapai $target buku. Alasan kegagalan ada di $work/failures.jsonl." >&2
  exit 1
fi
echo "Selesai: katalog berisi sedikitnya $target buku."
