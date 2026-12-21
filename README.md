# SnowDesk

A cozy snowy-desktop app for macOS 14 (Sonoma) or newer. It lives in the menu bar.

## What it does

- Snow that piles up on your windows, rain, storms, leaves, petals, fireflies, mist, clouds and shooting stars. Mix several at once.
- Seasons (Winter, Spring, Summer, Autumn, Monsoon) that set the weather, trees and river, optionally following the calendar.
- Festivals: Christmas, New Year, Valentine's Day, Easter, Holi, Halloween and Diwali, by date or by hand.
- 3D songbirds bank, glide, chase each other and perch on windows or accessible controls. Distant birds fly in loose flocks. Bats, butterflies and cicadas have separate controls.
- Under **Wildlife**, switch on **Ice skaters**, **Skiers** or **Sledders**. Each rider varies its pace along the snow and window edges. To send one immediately, use **Actions**.
- Seven snowman styles, 14 painted wallpapers, Christmas lights, a fireplace, a cozy room, Santa, a snowplough, frost and a snow globe.

It never gets in your way: clicks and typing always go to your apps, things fade when the pointer is near, hold ⌘ to drag or click them, and press ⌃⌥S to hide everything. The Performance section has a Battery Saver mode (used automatically in Low Power Mode).

## Desktop cats

Open **Control Panel → Pets** to choose up to four adult cats and six kittens. The count sliders keep your selected animals when adding more. Use individual switches to pick a particular combination. Cats and kittens can invite one another to play tag. Each animal chooses its next action using energy, fatigue, nearby playmates and visible objects. A cat can change its mind during a climb and spring back down. Animals dig only where snow has settled. Each cat has its own size, energy and outfit. Turn it on and click its Fur colour well to change the base coat. Markings stay with the cat. Cats share the selected primary display. Hold ⌘ to drag one. Use **Wildlife → UI ledges** to request Accessibility access for extra perches.

**Pets → Follow and play with pointer** lets one 3D cat at a time follow a moving pointer. Try a short flick near a kitten, then pause. It might watch, bat, pounce or wander off. Each cat has its own reaction time and cooldown. Turning this switch off stops pursuit while keeping head and eye tracking.

Cats can approach each other for a wrestling match, take turns grooming, cuddle or nap together. Confidence and sociability affect their choices. A surprise fall makes them warier for a while. The optional pet personality entries accept values from 0 to 1 for `confidence`, `sociability`, `curiosity`, `climbing`, `hunting`, `company`, `exploring` and `digging`. The strongest activity preference gets extra weight.

Cats plan jumps using exposed landing spots, nearby playmates, tree branches and reachable window edges. They can use lower surfaces to reach high toolbars and recheck the next landing if a window moves or closes. Enable **Wildlife → Birds** for chasing or **Wildlife → Cicadas** for up to 12 silent cicadas per display. Cats can sit on closed gift boxes, paw them open or jump away when a box vanishes. Turn off **Play tabs** in Pets to disable the temporary snow-covered paw tabs. These belong to SnowDesk and never open a browser or click an app control. Hold ⌘ and click a play tab to dismiss it.

For a quiet desktop, select one cat, zero kittens and **Pets → Chase a falling ball**. One ball drops at a time. A free cat watches it bounce, chases it and bats it away. A pause between rounds lets the cat do other things. Use **Weather → Snow** or the pet count sliders to add more activity whenever you like.

**Pets → Climb tabs and toolbars** lets cats climb the sides of windows and walk along the toolbar. Without Accessibility, SnowDesk estimates a single toolbar line from the window frame in supported browsers and editors. Enable **Exact tabs with Accessibility** and grant SnowDesk access in System Settings to follow individual tabs exposed by an app. You may need to renew access after rebuilding an ad-hoc signed app. A disappearing ledge releases its snow and the cat drops to the next surface. SnowDesk never opens or clicks browser tabs.

## Rendering and power

One or two cats use small transparent SceneKit views. Core Animation smooths movement between simulation updates. Larger groups share the main 3D view with wildlife and riders. Balanced and Saver modes sample process CPU time and adapt the refresh rate, down to 5 fps under load. Saver also reduces particle counts. Smooth mode requests 60 fps and bypasses adaptive throttling. Actual CPU use varies with hardware, display count, effects and interaction.

## Gifts and greetings

Use **Control Panel → Festivals**. **Gifts** controls Christmas presents and Santa drops. **Greetings** controls festival banners and gift messages independently. Both start off. Turning either off removes the matching content immediately.

**Actions → Edit greeting** saves up to 100 characters and previews the message. **Replay greeting** replays it even outside festivals. **Reset greeting** restores the default text. Turn greetings off to hide all messages.

Following a city keeps live weather in charge while seasons change the scenery. Picking weather manually ends city following. Festival weather and lights are temporary.

The built-in Holi and Diwali dates run through 2035. To supply a regional date or a later year, quit SnowDesk and set a key such as `defaults write local.snowdesk.app festivalDates -dict-add diwali-2027 10-29`, then reopen it. The key uses `holi-YYYY` or `diwali-YYYY` and the value uses `MM-DD`. The tables use [Holi dates](https://trenderhq.com/holi-dates-for-the-next-100-years-2027-to-2126/) and [New Delhi Diwali dates](https://www.panchangguru.com/diwali-calendar).

## Install (no build needed)

Paste in Terminal:

```bash
curl -fsSL https://github.com/arvind-m-dev/SnowDesk/releases/latest/download/install.sh | bash
```

## Build and customize

1. Install Apple's free developer tools (once):
   ```bash
   xcode-select --install
   ```
2. Edit the Swift files in `Sources/SnowDesk`.
3. Build:
   ```bash
   ./build.sh
   ```
   This makes `SnowDesk.app` (universal: Apple silicon and Intel) and `dist/SnowDesk.zip`.
   An app built on your own Mac opens without a Gatekeeper warning.

Run `swift test` for the regression suite. For a release, publish the matching `dist/install.sh`, `dist/SnowDesk.zip` and `dist/SnowDesk.zip.sha256` together. The generated installer checks the archive against the digest embedded at build time. The app is ad-hoc signed.

## License

MIT. See [LICENSE](LICENSE).
