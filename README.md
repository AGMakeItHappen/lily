<p align="center"><img src="docs/icon.png" width="128" alt="Lily's icon"></p>

# Lily

Tell your Mac what to do, by typing or by saying "Lily". Lily is a see-through interface over your whole screen that opens and closes apps, searches
the web, controls the Mac, clicks what you name, answers quick questions and runs commands you make yourself.

![The interface](docs/interface.png)

Nothing is switched on until you choose it. The first time Lily opens it asks whether to listen for its name, whether to open at login, and which
keyboard shortcut you want, if any. It comes with common websites and search places, and with no commands or shortcuts of its own.

## Install

You need macOS 14 or later, on Apple silicon or Intel.

**Download:** get `Lily-….zip` from [Releases](https://github.com/AGMakeItHappen/lily/releases), unzip it and move Lily to Applications.
Lily isn't notarized by Apple, so macOS refuses to open it the first time. Try to open it once, then go to
System Settings > Privacy & Security, scroll down and press **Open Anyway**.

**Or build it yourself:** download the source and double-click `Install.command`. This needs Apple's free command line tools for macOS 26 or later
(run `xcode-select --install`). `Uninstall.command` moves the app to the Trash and keeps your commands.

After an update macOS may ask for Lily's permissions again, because each build is signed only for itself.

**What was tested:** Lily was built on one Mac with Apple silicon and macOS 27. Each push is also tested by GitHub on
macOS 15 and 26 and on an Intel Mac: what commands mean, and that the app starts and draws its windows. These are automatic tests. Listening
through a real microphone, and clicking, typing and moving windows in other apps, have **not** been tried by hand in this version, on any Mac, and
nothing has been tried on macOS 14, which it is built for too. Please open an issue if something doesn't work on yours.

## Using it

- Open Lily from the Dock, from the flower in the menu bar, with your shortcut, or by saying "Lily".
- Arrow keys choose, Return runs, and Escape or a click on empty space puts it away. The up arrow brings back what you typed before.
- **Pin** keeps it on the screen while you use other apps.
- **Mic on / Mic off** switches the microphone. Off, it isn't used at all.
- **Settings** changes names, websites, themes, widgets, shortcuts and everything else.

## What you can say or type

New here? Say "start the lesson" for seven things to try, one after the other.
Not sure? Say "what can I say", or "what can I say about windows".

By voice, put "Lily" in front: "Lily, open Safari". Typed, leave it out. Small typos are fine, and `and` joins commands: `open Mail and close Safari`.
You don't need the exact words of this table: "could you turn it up a bit", "I want to listen to jazz" and "get rid of Safari for me" work too.

<!-- commands -->
### Apps, websites and searching

| Say or type | What happens |
| --- | --- |
| `open Safari` / `open Notes, Mail and Safari` | Opens any app on this Mac |
| `close Safari` / `force quit Mail` / `close everything` | Quits apps. Normal quitting still lets them ask you to save |
| `open youtube` / `go to github.com` | Opens a website |
| `search cute cats` / `search wikipedia for foxes` / `cats on reddit` / `images of cats` | Searches there. Add your own places in Settings > Names |
| `videos about origami` | Shows YouTube results inside the interface |
| `fluffy cats` | Lists where it could look. Answer with "YouTube" or "number two" |
| `save this page as recipes` | Then `open recipes` goes there |
| `directions to the airport` / `news about space` | Google Maps and Google News |
| `find resume` | Lists files with that name. Space previews one, Tab shows more to do |
| `close everything except Notes` / `hide everything else` | Closing asks first |
| `switch back` | The app you used before this one |
| `open a private window` | In the browser in front |
| `windows` / `switch window notes` | Finds an open window |
| `who is Ada Lovelace` / `what is a black hole` / `tell me about volcanoes` | A short answer from Wikipedia, shown and spoken. Other questions open a search |

### Sound and music

| Say or type | What happens |
| --- | --- |
| `play lofi` / `play lofi on Spotify` / `spotify next` / `what song is this` | Finds music, or controls the Spotify app |
| `play my workout playlist on Apple Music` / `use Apple Music` | Plays from your library in Music. After `use Apple Music`, a plain `play` does too |
| `volume up` / `volume 40` / `mute` / `next song` / `pause` | Sound and playback |
| `switch to my headphones` / `play the sound through the speakers` / `sound outputs` | Chooses where sound plays, by name or kind |

### This Mac

| Say or type | What happens |
| --- | --- |
| `brightness up` / `show desktop` / `lock` / `go to sleep` / `take a screenshot` / `wifi settings` | This Mac |
| `dark mode` / `keep my mac awake for 2 hours` / `wifi off` / `screen saver` / `eject` | Switches of this Mac |
| `empty the trash` / `restart` / `shut down` / `log out` | The same, but Lily asks first |
| `keep track of my time` / `how much time did I spend in Safari` / `which apps did I use today` | Counts how long each app is in front, once you ask for it. It stays on your Mac for two weeks |
| `skip ahead 30 seconds` / `go back 10 seconds` / `turn on captions` / `make the video full screen` / `play at double speed` | Steers YouTube, Netflix (skipping, full screen, muting) and QuickTime Player. Skipping also works for songs in Spotify and Music. YouTube's speed keys need a keyboard where Shift and the full stop make `>` |
| `send this page to mum` / `email this page to Anna` / `copy the link` / `translate this page to Spanish` | The page in front. You press Send yourself, and translating opens it in Google Translate |
| `how fast is my internet` / `is my wifi working` | The Mac's own speed test, which uses data like any other |
| `copy this too` / `paste the last three things` / `what's in my clipboard` | Collects several texts and pastes them together |
| `save this to my notes` / `save the clipboard to my notes` / `search my notes for budget` / `delete my last note` | Notes from what is selected or copied |
| `open YouTube in Safari` / `open this page in Chrome` | A browser of your choice, for once |
| `when am I free tomorrow` / `am I free at 3 pm` / `what's on my calendar next week` / `when is my meeting with Anna` | Looks between and through your events |
| `organize my downloads` / `sort the files on my desktop` | Sorts loose files into Pictures, Documents, Music, Movies, Archives and Installers. It asks first, and `put it back` undoes it |
| `open this with Preview` / `copy the path` | The file selected in the Finder |
| `where is my mouse` | Rings close in on the pointer |
| `time difference between Tokyo and London` / `what week is it` / `how many days until Easter` | More about time |
| `convert this to jpg` / `make this picture smaller` / `rotate this picture` / `resize this picture to 1200 pixels` | Pictures selected in the Finder. Each becomes a new file, and the old one stays |
| `combine these pdfs` / `make a pdf from these pictures` / `copy the text from this pdf` | PDFs and scans, all on your Mac |
| `remove the location from this photo` | Takes out where it was taken, before you share it |
| `why is my mac slow` / `what's using my memory` / `how much storage is left` / `what's my ip address` / `uptime` | How the Mac is doing |
| `tell me when the battery is at 80` / `warn me when the battery is low` / `tell me when my download is finished` | Speaks up when it happens |
| `check permissions` | What works, what doesn't, and where to switch it on |
| `make a strong password` / `make a password with 32 characters` | Copied, never shown, and left out of the clipboard history |
| `scan the qr code` / `make a qr code for example.com` | Reads one on the screen and shows where it leads before opening it, or makes one for your phone |

### Windows

| Say or type | What happens |
| --- | --- |
| `hide Safari` / `minimize` / `scroll down` | Windows |
| `left half` / `top right quarter` / `maximize` / `center the window` / `next display` | Moves the front window |
| `left third` / `right two thirds` / `top half` / `make this window bigger` | More places and sizes |
| `Safari on the left and Notes on the right` / `Mail and Calendar side by side` | Opens both if needed and arranges them |
| `save this layout as work` / `work layout` / `my layouts` | Remembers where the windows are and brings them back |

### Files

| Say or type | What happens |
| --- | --- |
| `open my latest download` / `open the last screenshot` / `show recent files` | The newest files first |
| `new folder called taxes on the desktop` / `move this file to documents` / `rename this file to report` / `how big is this file` | Works on what is selected in the Finder. `put it back` undoes it, and nothing is ever written over |
| `find documents about taxes` / `find photos from yesterday` / `find large files` | Searches your files by what is in them, kind, date or size |
| `zip these files` / `unzip this` | What is selected in the Finder |

### Clicking and the mouse

| Say or type | What happens |
| --- | --- |
| `click Save` / `press the Play button` | Finds that word on the screen and clicks it. If several match, you pick |
| `click in the middle 5 times every 0.5 seconds` | Clicks a place, with timing |
| `show numbers` | Numbers everything you can click in the app in front. Say or type a number, `double click 4` or `right click 4` |
| `show grid` | A grid over the screen for places without a button. Each number looks closer, `click` clicks there |
| `move the mouse left 200` / `start moving the mouse up` / `drag right 300` | The mouse without a mouse. Say `stop`, `faster` or `slower` while it moves |
| `keep scrolling` / `scroll down 3 times` / `scroll right` | Scrolls until you say `stop`. Touching the mouse stops it too |
| `pick a color` | From anywhere on the screen. Copies its code |

### Typing, dictating and editing

| Say or type | What happens |
| --- | --- |
| `type Hello, how are you?` / `start dictating` / `scratch that` | Types in the app in front. Dictating goes on until you say `stop dictating` |
| `press command shift T` / `press down five times` / `press enter` | Presses keys |
| `copy that` / `paste` / `undo` / `new tab` / `close tab` / `refresh` / `go back` / `full screen` / `zoom in` / `go to the top` | Everyday shortcuts, by name |
| `save this as a snippet called address` / `type my address` | Keeps the selected text under a name, and types it whenever you ask |
| `insert very before good` / `put a comma after hello` / `capitalize the word london` | Changes words that are already there |
| `select from hello to goodbye` / `delete the last sentence` | Whole stretches of text |
| `sort these lines` / `number these lines` / `make this a list` / `remove duplicate lines` / `join these lines` | Tidies the selected lines |
| `put this in quotes` / `add up these numbers` | Works on the selection too |
| `camel case hello world` / `snake case max size` / `all caps sale` | Types names the way programmers write them |
| `go to the second tab` / `last tab` / `new document` | Moves around in the app in front |
| `replace hello with goodbye` / `select the last 3 words` / `go to the end of the line` / `delete the word very` | Edits what you are writing |
| `spell capital s a m` / `how do you spell necessary` | Types letter by letter, or shows and says the letters |
| `heart emoji` / `insert a thumbs up emoji` | Any emoji by name, also in the middle of dictation, on Intel Macs too |
| `paste without formatting` / `paste the second last thing` | Pastes something other than the last thing as it is |
| `dictate in Spanish` | Types what you say in another language. Lily types until you stay quiet for a while |
| `clean dictation on` | Takes slips and false starts out of what you dictate (needs Apple Intelligence) |
| `menu export as PDF` / `choose Save As from the File menu` | Finds a command in the menus of the app in front and chooses it |

### Reading and writing help

| Say or type | What happens |
| --- | --- |
| `read this to me` / `translate this to French` / `define this` / `how many words is this` | Works with the text you selected. Open Lily to stop the reading |
| `make this uppercase` / `make this title case` | Changes the selected text |
| `fix the grammar` / `make this more polite` / `turn this into bullet points` | Rewrites the selected text (needs Apple Intelligence) |
| `summarize this` / `explain this` / `write an email to my boss saying I'm sick today` | Shows a summary or a draft (needs Apple Intelligence) |
| `summarize this page` / `what does this page say about prices` / `ask this page who wrote it` | Reads the page in front and answers (needs Apple Intelligence) |
| `read this page` / `how long is this article` | Out loud, or in words and minutes |
| `find pizza on this page` | Uses the search of the app in front |

### Time, calendar, lists and people

| Say or type | What happens |
| --- | --- |
| `timer 5 minutes` / `set a 10 minute pasta timer` / `how much time is left` / `add 2 minutes to the pasta timer` / `cancel all timers` | As many timers as you like, by name |
| `set an alarm for 7 am` / `wake me up at 6:30` / `start the stopwatch` | Rings while Lily is open and the Mac is awake |
| `focus for 25 minutes` / `remind me to call mum at 6pm tomorrow` | Hides distracting apps. Reminders go to Apple Reminders |
| `join my next meeting` / `when is my next meeting` / `am I free tomorrow` | Opens the video link, or shows the calendar |
| `schedule lunch with Sam on Friday at 1` / `book a call tomorrow from 3 to 4 pm` | Adds an event, and says so if you already have something then |
| `what are my reminders` / `mark call mum as done` | Shows them and ticks them off |
| `note call the bank` / `add milk and eggs to my shopping list` / `what's on my shopping list` / `take milk off my shopping list` | Notes and lists by any name |
| `remember that my parking spot is 42` / `what's my parking spot` / `where did I park` | Keeps what you tell it, on this Mac only. `what did I ask you to remember` shows it all, `forget my parking spot` drops it |
| `text Anna I'm running late` / `email Anna about lunch` / `call Anna` / `facetime Anna` | Finds them in your contacts and gets it ready. You always send it yourself |
| `how long until 5 pm` | Or until a date |
| `events` / `briefing` / `battery` / `what time is it` | Your day and your Mac |
| `what time is it in Tokyo` | The time there, and how far ahead it is |

### Quick answers

| Say or type | What happens |
| --- | --- |
| `20 percent off 80` / `average of 4, 8 and 15` / `what percent is 20 of 80` / `roman numerals for 2026` | Sums in words |
| `what time will it be in 3 hours` / `what's the date in 6 weeks` / `how many days in February` | Counting with time |
| `15 percent tip on 80 dollars` / `split 90 between 4` / `what day is Christmas` | Everyday sums and dates |
| `12 km to miles` / `15% of 80` / `days until 1 March` / `9 pm EST to IST` | Answers. Return copies |
| `100 dollars in euros` / `how much is 20 pounds` | Today's exchange rate |
| `weather in Paris tomorrow` / `will it rain` / `my city is Oslo` | The forecast, spoken or shown. Say your city once and Lily remembers it |
| `when is sunset` / `weather on Friday` | For your city or any other |
| `define serendipity` / `translate good morning to Spanish` | Dictionary, and translation on this Mac (macOS 26 or later) |
| `emoji heart` / `snippets` / `clipboard` / `copy text from screen` | Finds something and copies it |
| `terminal ls ~/Desktop` | Runs it and shows the output |
| `flip a coin` / `roll a dice` / `pick a number between 1 and 10` | Chance |

### Automatic, later and again

| Say or type | What happens |
| --- | --- |
| `when I say study time, open Notes and Safari` | Teaches Lily a command of your own |
| `when I say watch something, search YouTube for something` | Teaches a command with a gap. Then `watch cooking videos` works. `someone`, `somewhere` and `anything` are gaps too |
| `show my commands` / `what happens when I say study time` / `rename the command study time to work time` / `delete the command study time` | Looks after your own commands |
| `type hello world and press return` | Types, then presses the key |
| `focus for 25 minutes without Safari` / `how much focus time is left` / `take a break` | Keeps the apps you name hidden until the time is up. They are never closed |
| `airdrop this` / `email this file` / `text this picture` | Hands the files selected in the Finder to AirDrop, Mail or Messages. You choose who gets them |
| `copy my last screenshot` / `delete my last screenshot` | Without looking for it first |
| `open budget 2026` / `where did I save my resume` | When no app has that name, Lily looks through your files |
| `when I open Notes, mute the sound` / `when my Mac wakes up, open Notes` / `when I unplug my Mac, turn the brightness down` | Does it by itself from then on, while Lily is open. Also when an app closes or a screen is connected |
| `show my automations` / `delete the automation for Notes` | What happens by itself |
| `mute at 10 pm` / `at noon open Notes` | Any command that needs nobody watching, once, at a time |
| `type today's date` / `insert the time` / `type my email` | Types it for you. Your own details are the ones you asked Lily to remember, such as `remember that my email is sam@example.com` |
| `mission control` / `next desktop` / `open spotlight` / `open the settings of this app` | Gets around the Mac |
| `are you recording me` / `what data do you send` / `what's the volume` / `is dark mode on` | Answers about Lily and the Mac |
| `use the midnight theme` / `make yourself blue` / `show me the themes` | How Lily looks |
| `hide everything except Notes` / `open Safari on the left` | One app by itself, or opened in its place |
| `5 foot 10 in cm` / `180 cm in feet and inches` | Heights |
| `choose between pizza and pasta` / `pick two from Anna, Ben and Carl` / `roll two dice` / `tell me a joke` | Leaves it to chance |
| `which macOS do I have` / `which Mac is this` / `what's my screen resolution` | About this Mac |
| `turn off wifi and bluetooth` | The verb only has to be said once |
| `what should I wear today` / `is it windy` / `what's the UV index` / `air quality in Delhi` | More about the weather, for your city or another |
| `when is the next full moon` / `what's the moon phase` | Worked out on your Mac |
| `mute this tab` / `close the other tabs` / `go to the address bar` / `show my history` | For the browser in front |
| `restart Safari` / `Safari is frozen` | Closes an app and opens it again / force quits it, after asking |
| `side by side with Safari` | The app in front goes on the left, Safari on the right |
| `what's 15 times 23` | Works it out. Then "add 5 to that", "times 3" or "20 percent of that" goes on from the answer |
| `swap the windows` | The two you used last change places |
| `every 20 minutes remind me to look away` / `every hour say drink water` / `eye breaks` | Again and again while Lily is open, and only while you're at the Mac. `stop reminding me` ends it |
| `every weekday at 9 open Notes` / `every day at 3 remind me to drink water` / `routines` | Does it by itself while Lily is open |
| `go to sleep in 30 minutes` / `mute in 10 minutes` / `what's planned` | Any command, later |
| `next song 3 times` / `mute, wait 5 seconds and unmute` | Repeats, or waits in between |
| `again` / `do that three more times` | Repeats the last thing |
| `undo what you did` / `that's not what I meant` | Puts back the volume, windows, apps, light or dark mode, speakers and files how they were before the last command |
| `run my good night shortcut` / `show my shortcuts` | Anything you made in Apple's Shortcuts app, such as lights at home |

### Lily itself

| Say or type | What happens |
| --- | --- |
| `when you hear motion, I mean Notion` / `learn the word Kubernetes` / `my words` | Corrects words Lily hears wrong |
| `stop listening for 30 minutes` / `mic off` | Rests the microphone |
| `what did you say` | Says the last answer again |
| `say dinner is ready` | Says it out loud |
| `push to talk on` | Hold Option + Shift + Space while you speak, and let go when you're done. No name needed, and Lily doesn't have to listen for one |
| `keep listening` | No name needed for the next commands, until you say `that's all` or say nothing useful for ten minutes |
| `call yourself Jasmine` | One more name to listen for |
| `speak slower` / `change your voice` / `use the Samantha voice` | How Lily sounds |
| `sounds on` | A soft sound when Lily hears its name, and another when something didn't work |
| `what can I say here` / `what can I say in Safari` | What fits that app, with your own commands for it first |
| `start the lesson` / `skip this step` / `stop the lesson` | Seven things to try, each once the last one worked |
| `history` / `routines` / `spoken replies on` / `versions` / `check for updates` | Lily itself |
<!-- /commands -->

**Talking without the name.** After a spoken command Lily listens a few more seconds, so "Lily, open Notes" can be followed by just "new window".
Only clear commands count then; anything else is ignored. "That's all" ends it, and `follow up off` turns it off.

**Two things at once.** `open Notes then set a timer for 5 minutes`, or `volume 30 and dark mode`. Each part has to be something Lily knows.

**When it isn't sure.** If a sentence means nothing to Lily, it asks where to look, and you just answer. On a Mac with Apple Intelligence it first offers
a guess: say "my eyes hurt from this screen" and it asks whether you meant `brightness down`. It never runs a guess without your yes.

**Staying small.** Say `small mode` and Lily answers in a little bar at the top when you call it, instead of covering the screen. `full mode` goes back.

## Make your own

Say it: "When I say *movie night*, volume 60 and open Netflix." From then on "movie night" does that. Anything Lily understands can go in, and saying it
again with something else changes it.

For one app only: "In Safari, when I say *done*, close the tab." While another app is in front, "done" keeps its usual meaning.

Or type `new command`. Give it a name, the words that start it, and the steps it should do. Each command is one small file in
`~/Library/Application Support/Lily/Commands`, so you can share it. Import shows what is inside before adding anything.

```json
{
  "name": "Start work",
  "phrases": ["start work", "work mode"],
  "steps": [{ "do": "open-app", "value": "Calendar" }, { "do": "open-website", "value": "https://mail.google.com" }]
}
```

Steps: `open-app`, `close-app`, `open-website`, `open-file`, `web-search`, `show-videos`, `click`, `click-text`, `run-shortcut` (Apple Shortcuts),
`run-script` (anything Terminal can do; the extra words arrive as `$QUERY`), `say`, `copy-text`, `wait-seconds`, `tell-lily` (anything
you could type in the box).

`{query}` in a phrase is whatever is said after it. Any other name in curly brackets in a step, such as `Hi {person}`, is asked for before running.
Scripts get those as `$FILL_PERSON` and list them under `"blanks": ["person"]`.

Settings > Automatic has keyboard shortcuts for commands, routines that run at a time of day while Lily is open, and one command for login.

## Voice and privacy

- While Lily waits for its name, your Mac turns speech into text by itself, and macOS shows its orange dot. If your Mac can't do that for your
  language, Lily says so instead of sending sound away to wait for the name.
- Settings > Voice can learn how you say the name, from five tries. It keeps measurements of the sound, never a recording.
- Speech becomes text on your Mac if it can do that for the language. Otherwise the microphone button and dictation use Apple's servers, and the name isn't listened for.
- Lily understands commands in English, on a Mac in any language.
- Guesses, summaries and rewriting use Apple's language model on your Mac (macOS 26 or later with Apple Intelligence). That text isn't sent anywhere.
  You can switch guesses off in Settings > General.
- Notes and lists are plain text files in `~/Library/Application Support/Lily/Lists`.
- Automations ("when I open Notes, mute the sound") are kept in `automations.json` in the same folder. With none set up, Lily doesn't watch which apps open.
- Clipboard history is off until you turn it on, lives in memory only, and skips what password managers mark as private.
- Lily never clicks or types in the apps under "Never click or type in" in Settings > General. Password managers are there from the start.
- There is no account, no tracking and no server of ours. Searches go to the sites you search. Weather comes from
  open-meteo.com, which is sent the city, and exchange rates from frankfurter.dev, which is sent the two currencies.
  Short answers come from Wikipedia, which is sent the topic. Lily looks for a new version of itself
  only when you say `check for updates`.

**Permissions** are asked for only when something needs them: Microphone and Speech Recognition for talking, Accessibility for clicking, typing, scrolling and
moving windows, Screen Recording for finding words on the screen, Calendar, Reminders and Contacts for those. On macOS 27.3 and later, clicking uses
System & App Protection Override instead, which is broader: macOS warns that it can reach data in other apps. Skip it if you don't use clicks.

Typed terminal commands run on Return. Spoken ones only appear and wait for you. Lily asks first about sudo, rm, disk tools and downloads that run
themselves. That catches the obvious cases, not every one.

## For developers

No Xcode project, only `swiftc`. `Sources/Core.swift` turns words into actions and has no user interface.

- `Tests/run.sh` checks what the words mean, and opens nothing.
- `Tests/app/run.sh` checks what needs the app itself, in a throwaway folder and without taking the keyboard.
- `./build.sh folder universal` builds for both kinds of Mac. `Icon/make.sh` draws the icon again.

What changed in each version is in [changes.md](changes.md).

## License

Lily is free to use, change and share under the [MIT license](LICENSE).
