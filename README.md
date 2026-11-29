# PlayCountUpdater

Raises the play count of Apple Music tracks on the Mac in a way that survives **Sync Library** (iCloud Music Library).

## Why other scripts revert

Most scripts run `set played count of track to N`. That changes only the local library database. The value in iCloud stays the same, and the next cloud sync (often overnight) writes the old count back. Music doesn't treat the edit as something to upload.

When you actually listen to a song, Music records a *play*, and plays do sync. So this script doesn't edit the field. It makes Music register real, completed plays: it mutes Music, starts the track, seeks to the last second, waits until `played count` goes up, and repeats until the track reaches the count you asked for. Each play also updates `played date`, the same as a play you listened to.

Tested on macOS 26.7 with Sync Library on: play counts added this way were still correct after an overnight cloud sync.

Because it adds real plays:

- **It can only raise a count, never lower it.** If a target is below the current count, that track is skipped.
- Every added play counts as listening history. It shows up in Recently Played and may affect Apple Music recommendations and Replay.
- Each play takes about 3 seconds, so adding 100 plays takes about 5 minutes.

## Install

```sh
./install.sh
```

This compiles the script to `~/Library/Music/Scripts/Set Play Count.scpt`. If the Scripts menu (the scroll icon) isn't showing in Music, quit and reopen Music.

## Use from Music

1. Select one or more songs.
2. Choose **Scripts ▸ Set Play Count**.
3. Enter a number to set each song's count to, or `+N` to add N plays to each song.
4. Leave Music alone until it finishes. Music is muted while it works, and anything playing is stopped.

## Use from the terminal

```sh
./PlayCount.applescript get                    # selected songs: persistent ID, count, title
./PlayCount.applescript set 25                 # raise the selected songs to 25 plays
./PlayCount.applescript add 3 8B03A2A5CC298209 # add 3 plays to the song with this persistent ID
./PlayCount.applescript batch counts.tsv       # one "<persistent ID> <target>" per line
./PlayCount.applescript set 25 --dry-run       # show the plan without playing anything
```

The output of `get` is valid input for `batch`, so a bulk restore looks like this:

```sh
./PlayCount.applescript get > counts.tsv   # with the songs selected in Music
# edit the second column to the counts you want
./PlayCount.applescript batch counts.tsv --dry-run
./PlayCount.applescript batch counts.tsv
```

In a batch file, columns can be separated by tabs, commas or spaces. Anything after the second column is ignored, and lines starting with `#` are skipped.

## After running

The new plays sync like any other plays. To upload them right away, choose **File ▸ Library ▸ Update Cloud Library**. Afterward, check that the counts are still correct and that your other devices show them too.

## Troubleshooting

- **A track won't register plays:** close the Lyrics panel and make sure the song plays normally by hand. Songs that are unchecked (disabled) or unavailable in Apple Music can't be played, so they're skipped.
- **Streamed songs are slow:** a song that isn't downloaded has to buffer before it can seek. The script waits up to 30 seconds for each song to start.
- **macOS asks for permission to control Music:** allow it. This is the Automation permission for Terminal or Script Editor.
