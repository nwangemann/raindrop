# Design

One look for everything the app draws itself. The values live in `Raindrop/Theme.swift`; this page says why they are what they are.

## The idea

The app opens on the Earth at night, hanging in a dark sky. Everything the app adds sits in that sky: panels of dark glass, white text, and one colour that means water. The map is the picture; the app's own parts stay quiet around it.

## Decisions

- **Always dark.** The globe, the sky and the satellite imagery are dark or mid-toned, so light panels would be the brightest thing on screen and pull the eye from the map. The app asks for the dark appearance whatever the system setting, sheets included.
- **Glass, tinted with night.** Panels are a thin blur of the map behind them under a 55% wash of a deep blue (`Theme.night`), with a one-point pale edge and a soft shadow. The blur keeps them part of the scene; the wash keeps white text readable over bright imagery such as snow, desert or cloud.
- **Two shapes.** A card (corner radius 24, continuous) holds anything with more than one line. A capsule holds one line: the hint and the undo offer.
- **One colour per meaning.**
  - Water blue (`Theme.water`, the accent colour): the drop, the journey's line, progress, and the one button that moves the journey forward.
  - Sea green (`Theme.sea`): where a journey ends — the end marker, the ending line of the stage card and of the directions, and a drop that lands in the sea.
  - Amber (`Theme.warning`): something went wrong, or a tap that missed.
  - Everything else is white at full, secondary or 14% strength.
- **One typeface, rounded.** The system's rounded face throughout: friendlier than the default and close to the shape of a drop. Sizes are the system's text styles, so they follow the reader's text size: title 3 semibold for the stage name, subheadline for its detail and for buttons, footnote for supporting lines, with figures in fixed-width digits where they change in place.
- **Icons on tiles.** Each card or row opens with an icon on a soft square of its own colour (`IconBadge`). The icon says what kind of thing it is: a drop for the land before the first stream, a fork for a stream, waves for a river, a filled or open ringed drop for a lake or a reservoir, a flag for the end.
- **Three kinds of button.** A filled water capsule for the way forward (Next, Try again). A glass capsule for a step that is not the main one (Previous). A glass circle with one icon for the rest (Restart, Reset, Directions, About). Disabled buttons fade to 35%.
- **On the map.** The journey is water blue over a pale casing, so it reads on dark and light imagery alike; the part already travelled is solid, the part ahead pale, the current stage thicker. The straight hop from the drop to the first stream is a dotted white line, to show it is a guess.

## The icon

A raindrop falling to the Earth at night, with ripples where it is about to land and the river it becomes winding away below: the whole app in one picture. The drop is the same light-to-deep water blue as the journey's line, on the same night sky as the splash. The splash shows the same drop (`DropMark`), so the icon, the launch and the first screen are one thing.

The artwork is code: `swift scripts/make-icon.swift Raindrop/Assets.xcassets/AppIcon.appiconset/AppIcon.png` redraws the 1024-point image that is checked in. It has no transparency and no rounded corners of its own; the system cuts the shape. The dark variant is the same picture, which is already a night scene; the tinted variant is its greyscale (`… AppIcon-tinted.png tinted`), which iOS colours itself. Neither variant has been looked at on a home screen set to dark or tinted icons.

## Checked

Seen in the simulator in this look: the hint, the stage card, the directions list, the card for a drop in the sea, the icon on the home screen and the splash; later also the undo offer, the about screen, and the offline card at the largest text size. The loading card is on screen for about a tenth of a second with local data and has not been caught in this look.
