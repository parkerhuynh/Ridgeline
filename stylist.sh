#!/bin/sh
# Rebuilds Resources/stylist.js from a copy of the Closet repo: ./stylist.sh ../closet
set -e
{
    echo "// Made by stylist.sh from Closet's lib/taxonomy.js and lib/outfits.js. Change them there, not here."
    echo "(function () {"
    cat "$1/lib/taxonomy.js" "$1/lib/outfits.js" | sed -E "/^import /d; s/^export //"
    cat <<'JS'
globalThis.pick = function (closet, occasion, tempF, skipped) {
  const db = JSON.parse(closet), skip = new Set(JSON.parse(skipped));
  const { outfits: [best], missing } = suggest(db.items ?? [], db.feedback ?? [], { occasion, tempF, skip }, 1);
  return JSON.stringify(best ? { key: outfitKey(best.items), pieces: best.items.filter(i => i.photo).map(i => ({ name: i.name, photo: i.photo })) } : { missing: db.items?.length ? missing : [] });
};
})();
JS
} > "$(dirname "$0")/Resources/stylist.js"
