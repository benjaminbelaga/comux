cask "comux" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/benjaminbelaga/comux/releases/download/v#{version}/Comux-#{version}.dmg",
      verified: "github.com/benjaminbelaga/comux/"
  name "Comux"
  desc "Menu bar app showing AI coding assistant usage quotas"
  homepage "https://comux.app/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "Comux.app"

  uninstall quit: "app.comux.Comux"

  zap trash: [
    "~/Library/Application Support/app.comux.Comux",
    "~/Library/Caches/app.comux.Comux",
    "~/Library/HTTPStorages/app.comux.Comux",
    "~/Library/Logs/Comux",
    "~/Library/Preferences/app.comux.Comux.plist",
    "~/Library/Saved Application State/app.comux.Comux.savedState",
  ]
end
