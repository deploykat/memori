#!/bin/sh
# Renders every app icon (main + supporter alternates) and the 180px picker previews into the asset catalog.
cd "$(dirname "$0")/.." || exit 1
A=Memori/Assets.xcassets
render() { # name variant-script-args
  name=$1; shift
  if [ "$name" = Default ]; then set_dir=$A/AppIcon.appiconset; file=AppIcon.png; else set_dir=$A/AppIcon-$name.appiconset; file=AppIcon-$name.png; fi
  mkdir -p "$set_dir"
  "$@" "$set_dir/$file"
  echo '{"images":[{"filename":"'$file'","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$set_dir/Contents.json"
  lower=$(echo "$name" | tr A-Z a-z)
  pv=$A/icon-preview-$lower.imageset; mkdir -p "$pv"
  sips -s format png -z 180 180 "$set_dir/$file" --out "$pv/preview.png" >/dev/null
  echo '{"images":[{"filename":"preview.png","idiom":"universal"}],"info":{"author":"xcode","version":1}}' > "$pv/Contents.json"
}
render Default swift scripts/make-icon.swift default
for v in Black Orange Calico Winter; do render $v swift scripts/make-icon.swift "$(echo $v | tr A-Z a-z)"; done
render Paw swift scripts/make-icon-paw.swift
