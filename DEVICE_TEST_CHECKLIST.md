# Device test checklist

Nothing here has been done yet. Write down the phone model, iOS version and date, and note results
even when they are bad: the tuning values depend on them.

For numbers, tap the version on the main menu five times in a Debug build and switch on the overlay.

## One phone

- [ ] Installs, opens in landscape, asks for camera access only when play starts.
- [ ] Refusing camera access shows a message with a link to Settings.
- [ ] The weapon sits at the lower right, points forward and stays still when the phone turns, in both
      landscape directions.
- [ ] Paintballs leave the muzzle and land at the centre of the reticle.
- [ ] Training: targets stay in place in the room while walking; score, reload and pause work.
- [ ] All weapons: sound, haptics, reload and switching match the animation.
- [ ] Buttons are reachable; left-handed layout and layout editor work.
- [ ] Ten minutes of training: note frame rate, inference time, temperature and battery use.

## Cards

- [ ] The printed card is recognised in Settings > CHECK PLAYER CARDS.
- [ ] Note the longest distance at which it reads in bright and in dim light.
- [ ] Note the widest angle at which it reads.

## Two phones

- [ ] JOIN ROOM finds the room; a wrong code is refused; the invite scan works.
- [ ] A player with a card is identified; note how long it takes.
- [ ] Shots at torso, arms and legs count. Shots at the head and next to the body do not.
- [ ] A third person without a card is never hit.
- [ ] Two players crossing in front of each other never swap names.
- [ ] Repeat the crossing with clearly different clothes, then with nearly the same clothes.
- [ ] Half of the body behind a door or sofa: only the visible part can be hit.
- [ ] Repeat identification in daylight, in warm lamp light and in a dim room.
- [ ] One player in landscape left, the other in landscape right: hits still land where aimed.
- [ ] Film both screens in slow motion and note the time from shot to health change.
- [ ] Switch Wi-Fi off for 10 seconds: the player returns with the same score.
- [ ] Lock one phone: the match pauses. Take a call during a match: the camera comes back afterwards.
- [ ] Results agree on both phones. PLAY AGAIN and LOBBY & LOADOUT work.

## Three or more phones

- [ ] With two people close together, hits go to the one under the reticle or to nobody.
- [ ] Free For All, Team Deathmatch and Last Player Standing each finish correctly.
- [ ] A 10-minute match completes without disconnects; note temperature on every phone.
