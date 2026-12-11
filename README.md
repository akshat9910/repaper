# Repaper

A small macOS menu bar app for flipping through wallpapers and setting the one you like.

Click the icon in the menu bar and a small window shows you a wallpaper. Like it? Set it.
Not your thing? Press next. That is the whole app.

<p>
  <img src="docs/browse.png" width="300" alt="The main window: a wallpaper preview with previous, set and next buttons">
  <img src="docs/browse-dark.png" width="300" alt="The main window in dark mode, after a wallpaper was set">
</p>
<p>
  <img src="docs/favorites.png" width="300" alt="The favorites grid">
  <img src="docs/settings.png" width="300" alt="The settings pane">
</p>

<sub>The screenshots show a placeholder gradient where a real wallpaper would be.</sub>

## Features

- **Browse** with the arrow buttons or the left and right arrow keys.
- **Set as wallpaper** with one click, or the Return key.
- **Categories:** Top picks, Nature, Mountains, Ocean, Space, City, Abstract, Minimal.
- **Favorites:** keep the ones you like and come back to them later.
- **Download** the full-size file to your Downloads folder.
- **Two sources:** [Wallhaven](https://wallhaven.cc) works out of the box.
  [Unsplash](https://unsplash.com) works once you add your own free access key.
- **Open at login**, if you want it always there.
- No accounts, no tracking, and no third-party code.

## Install

### Download the app

1. Get `Repaper.zip` from the [latest release](https://github.com/akshat9910/repaper/releases/latest)
   and unzip it.
2. Drag `Repaper.app` into `/Applications`.
3. Remove the download quarantine flag. **macOS will refuse to open the app otherwise:**

   ```sh
   xattr -dr com.apple.quarantine /Applications/Repaper.app
   ```

4. Launch it, then look for the picture icon in your menu bar:

   ```sh
   open -a Repaper
   ```

Step 3 is needed because the app is signed ad-hoc rather than notarized. Notarizing
requires a paid Apple Developer account. If you would rather not trust a downloaded
binary, build it yourself as shown below. It takes about a minute.

### Or build from source

```sh
git clone https://github.com/akshat9910/repaper.git
cd repaper
./build.sh --install
```

`build.sh` builds a release version into `build/Repaper.app`. With `--install` it also
copies the app to `/Applications`. This needs Xcode.

To run it from Xcode instead, open `Repaper.xcodeproj` and press Run.

### Requirements

- macOS 14 (Sonoma) or later, on Apple Silicon or Intel
- Xcode, only if you build from source

Repaper is built and tested with Xcode 26.4 on macOS 27. Older versions of Xcode and
macOS have not been tested.

## Using it

1. Click the picture icon in the menu bar.
2. Use the arrows to look through wallpapers. The menu at the top left picks a category.
3. Press **Set as wallpaper** when you find one you like.

The heart icon at the top opens your favorites. The gear icon opens the settings.

### Adding Unsplash (optional)

1. Create a free developer account at [unsplash.com/developers](https://unsplash.com/developers)
   and register an application.
2. Copy the application's **Access Key**.
3. In Repaper, open the settings, paste the key, and press **Save**.

Repaper checks the key with one real request and tells you whether it works. Free keys
allow a limited number of requests per hour. One request loads a page of 30 photos, so
that is plenty for one person.

## Good to know

**Other desktops (Spaces).** macOS only lets an app change the wallpaper of the Space
that is in front. So Repaper remembers your choice and applies it to each other Space
when you switch to it. If you press **Set as wallpaper** while a full-screen app is in
front, you will see the new wallpaper as soon as you go back to a desktop.

**It gets out of the way.** If you pick a wallpaper some other way, for example in
System Settings, Repaper notices within about 20 seconds and stops applying its own,
until the next time you press **Set as wallpaper**.

**Previews sharpen.** A small preview shows first. If you stay on a wallpaper for a
moment, Repaper downloads the full-size file and swaps in a sharp version. Full-size
files are only downloaded while the window is open.

## Privacy

Repaper talks to the wallpaper sites and to nothing else:

- `wallhaven.cc`, for the list of wallpapers and the pictures themselves
- `unsplash.com`, only if you added an Unsplash key

There is no analytics and no account. Everything it saves stays on your Mac:

| What | Where |
|---|---|
| Favorites, and the pictures currently set as wallpaper | `~/Library/Application Support/Repaper/` |
| Downloaded full-size files (a cache, capped at about 500 MB) | `~/Library/Caches/Repaper/` |
| Cached preview images | `~/Library/Caches/io.github.akshat9910.Repaper/` |
| Settings, including the Unsplash key if you add one | macOS preferences for `io.github.akshat9910.Repaper` |

The Unsplash key is only ever sent to `api.unsplash.com`.

## Development

Run the tests:

```sh
xcodebuild -project Repaper.xcodeproj -scheme Repaper -derivedDataPath build test
```

These tests never touch the network and never change your real wallpaper. Tests that
call the real websites are skipped unless you ask for them:

```sh
# Wallhaven
TEST_RUNNER_LIVE_API=1 xcodebuild -project Repaper.xcodeproj -scheme Repaper -derivedDataPath build test

# Unsplash
TEST_RUNNER_UNSPLASH_ACCESS_KEY=your-key xcodebuild -project Repaper.xcodeproj -scheme Repaper -derivedDataPath build test
```

Making a release:

```sh
git tag v1.2.0
git push origin v1.2.0
```

Pushing a tag that starts with `v` makes GitHub Actions build the app and publish it
as a release, with the zip attached. The tag's number becomes the app's version.

Where things are:

| Folder | What is in it |
|---|---|
| `Repaper/Model` | `BrowserModel`, the logic behind every button |
| `Repaper/Sources` | One file per wallpaper site |
| `Repaper/Services` | Files on disk, previews, favorites, settings, and setting the wallpaper |
| `Repaper/Views` | The SwiftUI screens |
| `RepaperTests` | The tests |

## Uninstall

1. If your current wallpaper came from Repaper, pick a different one in System Settings
   first. The picture lives in Repaper's own folder.
2. Quit Repaper from its settings pane, then delete `/Applications/Repaper.app`.
3. Delete the saved data:

```sh
rm -rf ~/Library/Application\ Support/Repaper
rm -rf ~/Library/Caches/Repaper ~/Library/Caches/io.github.akshat9910.Repaper
defaults delete io.github.akshat9910.Repaper
```

## Credits

The wallpapers come from Wallhaven and Unsplash and belong to the people who made or
uploaded them. Repaper contains no wallpapers of its own. Photos from Unsplash are
credited to their photographer inside the app.

Repaper is an independent project. It is not affiliated with or endorsed by Wallhaven
or Unsplash.

## License

[MIT](LICENSE)
