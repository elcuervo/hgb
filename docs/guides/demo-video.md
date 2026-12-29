# Bloodshot short

On Apple Silicon with Xcode command line tools and Ruby, run `nix shell nixpkgs#ffmpeg-headless -c bash tools/video/render.sh`. It uses the pinned Bloodshot 0.1.1 Metal renderer to create `build/film/hgb.mp4`, `poster.png` and the editable `hgb.json`. Edit `tools/video/hgb.rb` to change the cut.
