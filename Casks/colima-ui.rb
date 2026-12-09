cask "colima-ui" do
  # version and sha256 are rewritten by .github/workflows/build.yml after each
  # signed, notarized build is published. Until the first build runs, this cask
  # points at a release that doesn't exist yet.
  version "0.3.10"
  sha256 "ab7ac0d2a80af8e955f4c2b24070391a1fb7c64b490c5398c2ff0ec4e9321f90"

  url "https://github.com/georgeharker/homebrew-colima-ui/releases/download/v#{version}/ColimaUI_#{version}_aarch64.dmg",
      verified: "github.com/georgeharker/homebrew-colima-ui/"
  name "ColimaUI"
  desc "Desktop GUI for Colima, Docker and Kubernetes"
  homepage "https://github.com/vnknowledge2014/colima-ui"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on formula: "colima"
  depends_on :macos

  app "ColimaUI.app"
  binary "#{appdir}/ColimaUI.app/Contents/MacOS/cui"

  zap trash: [
    "~/.colima-ui",
    "~/Library/Application Support/com.colima.ui",
    "~/Library/Caches/com.colima.ui",
    "~/Library/Preferences/com.colima.ui.plist",
    "~/Library/Saved Application State/com.colima.ui.savedState",
    "~/Library/WebKit/com.colima.ui",
  ]
end
