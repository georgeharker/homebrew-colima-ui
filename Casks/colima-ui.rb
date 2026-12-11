cask "colima-ui" do
  # version and sha256 are rewritten by .github/workflows/build.yml after each
  # signed, notarized build is published. Until the first build runs, this cask
  # points at a release that doesn't exist yet.
  version "0.3.12"
  sha256 "1bc749a72e607033bc4f421cbc7a9351de9cd53ffb5ed7b20f3587c9c87cfe32"

  url "https://github.com/georgeharker/homebrew-colima-ui/releases/download/v#{version}/ColimaUI_#{version}_aarch64.dmg"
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
