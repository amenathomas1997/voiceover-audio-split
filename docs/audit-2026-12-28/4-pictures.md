# Part 4: pictures, camera, documents, assistant, braille

This is the state before the repairs, which are in version 1.4.12. What became of the findings is in [the record of the audit](../AUDIT-2026-12-28.md).

Commit c0c301b. Read only: nothing was built, run or changed. Two small calculations (findings 11 and 12) were made on paper in Python and say so. All paths are under `App/Sources/`.

4 HIGH, 15 MEDIUM, 8 LOW.

"Certain" means it follows from the code as read. Nothing here was seen happening on a Mac.

## HIGH

### 1. With the AI on this Mac, Describe Image can describe the whole screen, or the item the cursor was on before, as "what the VoiceOver cursor is on".

- **Severity:** HIGH. Certain by code; how often needs a Mac.
- **Where:** Assistant.swift:198-202 and 242-247; SpeechTools.swift:228-242 and 257; PictureTalk.swift:24; Assistant.swift:108-112, 451 and 501.
- **How it happens:** AI on this Mac, speech history or captions on (or VoiceOver's AppleScript setting off). Press the describe key on a picture.
  - Line 198 uses `cursorBounds()` for the Mac's own AI, not `cursorBoundsNow()`. While VoiceOver rests from the app's questions that gives an answer up to 5 seconds old, or nil.
  - An old answer: the place the cursor was at before is pictured and described as the item you are on now.
  - Nil: `taken(of: nil)` pictures the whole display, and the model is told "It is what the user's VoiceOver cursor is on."
  - Then it can also leave the Mac. Choose Claude in Settings with sending allowed, and ask a follow-up in the same window: the whole-screen picture is sent to Anthropic. The guard at line 110 looks only at the setting, not at what the picture is of. The same can happen without the user if `AI.usesOnDevice` changes between line 451 and line 501.
- **Why it isn't already handled:** The audit of 9 December fixed exactly this for the cloud only ("the AI on the Mac sends nothing"). That reason covers privacy, not the false description. The fix of 28 December for Photos' grid (`Pictures.isOn`) is used by AutoDescribe only. The code's own comment at SpeechTools.swift:244-247 says that speech history puts VoiceOver to rest most of the time, and that a command must not use the guess.
- **Fix:** Use `cursorBoundsNow()` for both, and apply `maySend` for both, with a message that leaves out "nothing was sent". That also closes the way to Anthropic, except with VoiceOver off, where the whole screen is what was agreed to.

### 2. A follow-up such as "Tell me more" about a picture with unreadable writing goes to the model freely, held back only by a sentence, which this project measured not to work.

- **Severity:** HIGH, since made-up writing is the complaint this code is the cure for. The path is certain; that the model then invents is likely, and needs `--check-ai` or a person to confirm.
- **Where:** PictureTalk.swift:46, 73-74 and 86-90; Assistant.swift:87 (`Claude.system`); OnDeviceAI.swift:264-275 and 302.
- **How it happens:** Describe a letter or a record sleeve whose print is too small. The description is safe (`look`). Then ask "Tell me more" or "Describe it in more detail". `needsReading` is asked whether it can only be answered by reading; its guide says false for what can be seen. The way is then `.withoutWriting`: a free answer under a system prompt that says "Read any text in it exactly", plus the note "Never say what it says."
- **Why it isn't already handled:** PictureWords.swift:4-5 says telling the model that the writing is too small "changed nothing", and OnDeviceAI.swift:225-227 says being told so in words did not keep it from it. The 28 tried questions were about telling reading questions from others. `--check-ai` asks only "When does it open?" and "What color is it?" (AppDelegate.swift:417); no open question is tried. The unit test checks only that the way is `.withoutWriting`.
- **Fix:** Answer `.withoutWriting` through a form like `SeenInDetail`, with the user's question as the question and the guide "never what it says". At the least, use a system prompt without "Read any text in it exactly" there.

### 3. The medicine label reader takes "2.5 mg" for a repeat of "25 mg", so after a misreading the right dose is never said nor copied.

- **Severity:** HIGH for what it can cause. Certain once a frame was misread; how often the recognizer drops a point is not known.
- **Where:** Readers.swift:241-257 (`isRepeat`, `normalized`), 225-228 and 262-265.
- **How it happens:** Turn a bottle in front of the camera. One frame reads "Warfarin 25 mg tablets" (the point lost to glare or blur), later frames read "Warfarin 2.5 mg tablets". `normalized` keeps only letters and digits, so both are "warfarin25mgtablets", and the digits compared at line 248 are "25" and "25". The second line counts as heard. It is not spoken, and the text copied at the end has only the wrong one. "1.25", "12.5" and "125" are the same in this way, and so are "1-2 tablets" and "12 tablets".
- **Why it isn't already handled:** Line 246-248 was written for the same danger ("50 mg" and "250 mg") and compares digits only. LogicTests.swift:848-853 has no case with a decimal point.
- **Fix:** Compare the numbers as written: the list of matches of `\d+(?:[.,]\d+)?` in each line, in order. When only that differs, say the line.

### 4. Describe Video can send another app's window to Anthropic, and describes that window as the video.

- **Severity:** HIGH (a picture of something else than agreed leaves the Mac). Certain by code; needs Claude chosen, a key and sending allowed.
- **Where:** Assistant.swift:325-332 (`?? candidates.first`), 303-309 and 455.
- **How it happens:** Watch a video in a player set to float on top. Such a window is not on layer 0, so the front app has no candidate, and the frontmost ordinary window of any other app is taken: the mail or the bank page behind it. The same happens when the front app has no window open (Finder, or a player whose window was closed). The user hears "Describing", then a description of the other window.
- **Why it isn't already handled:** The consent text and the caption in Settings say "a picture of the front window". The rule `maySend` guards the item under the cursor only. For Read Window, Screen OCR and Watch This Window the same fallback stays on the Mac, and Watch names the app; Describe Video names nothing.
- **Fix:** For a picture that leaves the Mac, no fallback: throw "No window to read." Better for describing on the Mac too. Allowing the front app's own floating windows (layer above 0) would make the command work with such players.

## MEDIUM

### 5. A picture counts as readable by the writing that was found, so large print beside writing that recognition missed gives the model a free hand.

- **Severity:** MEDIUM. Likely; how often is a guess.
- **Where:** PictureWords.swift:49-52; PictureTalk.swift:44 and 71-72; also PictureWords.swift:67 (`isAll`).
- **How it happens:** A poster or a letterhead whose title is read well, with handwriting or blurred small print below that recognition returns nothing for. 100 percent of the lines found are clear, so `isReadable` is true. The description and every question ("What does it say underneath?") are answered freely, with only the title given. `needsReading` is not asked at all on this path. An automatic description says "It says: SPRING FAIR." as if that were all.
- **Why it isn't already handled:** The code knows that recognition can find nothing where there is writing (the "I can't find any writing in it that I can read" answer at line 50), but only for a picture with no lines at all. The note says to use only these words, which is again a request in words.
- **Fix:** Take the free way for windows and dialogs as measured, but for a picture (a photo, an image role) use `look` and `joined`. Or ask `look` first, and go free only when the clear lines cover most of the height that has writing.

### 6. What the text recognition is unsure of is spoken as fact: letters are believed by their size alone.

- **Severity:** MEDIUM. Certain that the confidence is ignored; that wrong words come of it is likely.
- **Where:** PictureWords.swift:27 and 140-145.
- **How it happens:** A photo with large handwriting, a curved shop sign or a blurred label. Vision nearly always gives a best guess, with a low confidence. `isClear` asks for 9 pixels of height and 4 of width per letter, and the guess is said as "It says: ...".
- **Why it isn't already handled:** The size limits were measured with printed "letters and lists" (line 25-26). The model's `hasWriting` stops letters found in a fence only when there is no writing in the picture at all. LabelReader does ask for a confidence above 0.5 (Readers.swift:200), so the app has the rule elsewhere.
- **Fix:** Keep the candidate's confidence in `Line` and let `isClear` ask for more than 0.5, as LabelReader does. Try it on a few handwritten photos.

### 7. Identifying money with the AI on this Mac still asks for a free reading.

- **Severity:** MEDIUM. The path is certain; a wrong value is a guess until tried with banknotes.
- **Where:** Readers.swift:310-325; OnDeviceAI.swift:186-189.
- **How it happens:** The picture is the 90th camera frame, sharp or not, note in view or not. `Claude.send` goes to the model's free answer, under "Read any text in it exactly". The value of a note is writing. By the project's own finding, writing the model can't make out is invented.
- **Why it isn't already handled:** The changelog says "Identifying money has not changed either" and gives no reason. The request does say "if you're not sure, say so", which is the kind of sentence that was found not to help.
- **Fix:** Run `PictureWords.recognize` on the frame as well. If the numeral the model names is not among the numbers read, say that it isn't sure and to hold the note closer or flatter.

### 8. A second banknote can be held up while the first is still being identified, and the first one's answer is then said for it.

- **Severity:** MEDIUM. Certain by code.
- **Where:** Readers.swift:276 and 310-325.
- **How it happens:** Identify note A. The camera stops, "Identifying" is said, and the answer takes some seconds. Press the command again with note B. `feed.isRunning` is false, so it starts, and "This is a 20 euro note" (A) is heard while B is held up.
- **Why it isn't already handled:** The only guard is that the camera isn't running. There is no count of runs, and the answer is spoken whatever happened since.
- **Fix:** A run counter: an answer that belongs to an earlier run is dropped. Or refuse with "Still identifying" while an answer is awaited.

### 9. After a description that failed, the window offers a follow-up question, which is answered without any picture.

- **Severity:** MEDIUM. Certain that no picture goes along; an invented answer is likely with the AI on this Mac.
- **Where:** Assistant.swift:495-511 (messages are kept only on success), 438 and 563.
- **How it happens:** Describe an image; the model declines, times out or the network fails. The window opens with "Describe the item under the VoiceOver cursor", the error, and a field called "Follow-up question". Ask "What color is it?" `messages` is empty, so `all` holds only that sentence, `PictureTalk` isn't used, and the model is asked about a picture it doesn't have.
- **Why it isn't already handled:** `turns` shows the exchange and `messages` doesn't have it. Nothing tells the user or the model that the picture is gone.
- **Fix:** Keep the picture message when sending fails, and send it again with the next question. Or, when the last description failed, answer that there is no picture and to press the key again.

### 10. New Conversation, pressed while an answer is awaited, does not end the old one: its answer is spoken in the new conversation, and its picture goes along with the next question.

- **Severity:** MEDIUM. Certain by code.
- **Where:** Assistant.swift:412-415, 499-505 and 570.
- **How it happens:** Ask or describe something, press New Conversation before the answer comes. `turns` and `messages` are emptied, but the task goes on. `messages.append(message)` puts the old picture into the new conversation, and the old answer is shown and spoken. With Claude, the next question sends that picture again.
- **Why it isn't already handled:** Ask is disabled while busy; New Conversation isn't, and there is no counter or cancelled task.
- **Fix:** Keep the task, cancel it in `newConversation()`, set `busy` to false, and drop a reply whose conversation number is not the current one.

### 11. An automatic description from memory can hold another picture's words, because two pictures that differ only in their writing count as the same.

- **Severity:** MEDIUM. The logic is certain; how often is not known.
- **Where:** AutoDescribe.swift:140-144, 235 and 247-248; Pictures.swift:119 and 142-149.
- **How it happens:** Slides, quotes or memes shown one after another in the same place under the same or no name. The comparison is the brightness of 16 by 16 squares, and up to 4 of 255 on average is "the same". On paper, two pages whose title alone differs come out about 1.2 apart (black print on white, 10 to 25 percent ink); a whole page of other text comes out near 8. So the slide "Revenue up 4 percent" gets the remembered "It says: ..." of the slide before. The look at the end (line 235), meant to catch a changed picture, passes it too.
- **Why it isn't already handled:** PictureTalk.swift:101-102 knows it: "two dialogs can differ by a word and look the same", and goes by the data. AutoDescribe goes by looks, which was enough while descriptions held no words.
- **Fix:** For a description that holds writing, read the words again (it takes a moment once the reader is ready) and use the memory only when they are the same. Or compare on a finer grid by the largest difference of a square, not the average.

### 12. With speech history or captions on, automatic descriptions can be kept from ever learning where the cursor is, and not knowing counts as having left the picture.

- **Severity:** MEDIUM. Likely; depends on how fast VoiceOver answers, so a Mac has to confirm.
- **Where:** AutoDescribe.swift:49, 88-91 and 107-114; SpeechTools.swift:35, 51, 236-240 and 257; Controller.swift:117 and 133; Sparing.swift:24.
- **How it happens:** Both ask VoiceOver every 350 thousandths of a second from one shared budget, and each answer is followed by a rest 19 times as long. At the app's start their clocks begin together, 0.5 seconds apart, so automatic descriptions always look 150 thousandths of a second after speech history. If an answer takes between about 8 and 17 thousandths of a second, VoiceOver is resting each time they look. Worked out on paper with steady answers, every one of 857 looks but the first was refused; with answers that vary by a fifth, up to 60 percent of the looks came more than 5 seconds after the last good one.
  - After 5 seconds without an answer `cursorBounds()` gives nil. `check()` then drops the picture and cancels the work.
  - When an answer comes again, the same picture counts as newly landed on and its description is said again, though the user never moved.
- **Why it isn't already handled:** `isStill` treats a cursor that VoiceOver doesn't tell as still there (line 195-197); `check()` treats it as gone. The comment at SpeechTools.swift:244-247 confirms that speech history leaves VoiceOver resting most of the time.
- **Fix:** Let `cursorBounds` tell "not known" from "no cursor", and have `check()` change nothing on "not known". Against the waiting itself: give each asker its turn, or let speech history and the cursor be asked in one script.

### 13. Watch This Window loses new lines for good while anything in the window keeps changing.

- **Severity:** MEDIUM. Certain by code.
- **Where:** ScreenWatch.swift:108-122.
- **How it happens:** Watch an installer with "Time remaining: 43 seconds", or a call with a running timer. Every look has a new line, so after three looks only one in 20 seconds is spoken. `lines = now` (line 111) has already been set when a look is skipped (line 119). "Installation complete. Click Restart" that comes in a skipped look counts as old at the next one, and is never said. At one look every 4 seconds, about four of five are skipped.
- **Why it isn't already handled:** Saying a changing clock only now and then is on purpose, and right. That other new lines are lost with it is not mentioned in the comment, the changelog or docs/TESTING.md.
- **Fix:** Set `lines = now` only when nothing is new or the lines are spoken. A later look then says everything that is new since the last time something was said and is still there.

### 14. A scanned page that carries a little real text (a stamp, a header, "Scanned with ...") yields only that text, and the page itself is lost without a word.

- **Severity:** MEDIUM. Certain by code.
- **Where:** ScanReader.swift:227-232; AccessiblePDF.swift:341-349; DocReader.swift:168.
- **How it happens:** Open in Scan and Read, or make accessible, a scan from a phone app that adds a text line at the foot, or a court or fax copy with a stamped header. `page.string` is not empty, so the picture of the page is never recognized. Scan and Read reads out "Scanned with ..." for each page and says "Text found". The accessible PDF holds only those lines. The note about left-out pictures doesn't say that the page's text was in them. The Doc Reader says "loaded" and doesn't point to Scan and Read.
- **Why it isn't already handled:** Any single character counts as text. DocumentCheck.swift:175 has the better rule (under 20 characters a page is "probably a scanned picture") and is not used here.
- **Fix:** Recognize the page too when its text is under about 100 characters and it holds a picture as large as the page (`hasPictures` has most of that), and keep whichever is longer.

### 15. Scan and Read, and Read Window, still read across two columns, and can say a row's parts in the wrong order.

- **Severity:** MEDIUM. Certain by code.
- **Where:** ScanReader.swift:21-28, 151, 232 and 236; ScreenText.swift:19.
- **How it happens:** Lines are sorted by the height of their middle only. A letter in two columns comes out as left line 1, right line 1, left line 2, right line 2. In one row, "Total" and "45.00" are read in either order, by a hair of tilt. In Read Window a sidebar is mixed into the text beside it. "Make accessible" from Scan and Read's text takes over that order.
- **Why it isn't already handled:** AccessiblePDF.swift:38-43 describes this fault and cures it, for its own use only; the changelog speaks of Scan to Accessible PDF. ScreenOCR has its own `ordered`. Neither the changelog nor the audit of 9 December names Scan and Read as left open.
- **Fix:** In `TextRecognition.text(in:)` join `AccessiblePDF.readingOrder(...)`, and use the same for `found` at line 151.

### 16. Closing the Scan and Read window doesn't stop the reading of a file: "Still reading…" goes on, and the whole text is spoken later with no window there.

- **Severity:** MEDIUM. Certain by code.
- **Where:** ScanReader.swift:133-140, 202-220 and 295.
- **How it happens:** Choose a scanned PDF of 100 pages, then close the window. `onDisappear` calls `stop()`, which ends only the camera. The notice is spoken every 20 seconds until the last page, and then up to 20,000 characters are said over whatever the user is doing. Starting a camera scan meanwhile has the same end: the file's text replaces the scan's.
- **Why it isn't already handled:** `reading` is raised only by a newer file.
- **Fix:** Raise `reading` and end the notice in `stop()` and `begin()`, and have the loop over the pages stop when the number has changed.

### 17. A PDF with a password is said to hold no text, and the Doc Reader sends the user on to Scan and Read, which says the same.

- **Severity:** MEDIUM (bank and pay statements are often locked). Certain by code.
- **Where:** ScanReader.swift:195 and 223-233; DocReader.swift:175 and 191; AccessiblePDF.swift:337-354 and 461.
- **How it happens:** Open a locked statement in the Doc Reader: "No text found in ... For scanned pages, use Scan and Read." There: "No text found in ...". Make a File Accessible: "No text was found, so there's nothing to save." Each page is first drawn and recognized for nothing.
- **Why it isn't already handled:** Only DocumentCheck.swift:25-27 looks at `isLocked`, and says it well.
- **Fix:** Check `isLocked` in all three places and use the sentence from DocumentCheck.

### 18. The document check says nothing about missing headings when a Word file has a title in the Title style.

- **Severity:** MEDIUM. Certain by code.
- **Where:** DocumentCheck.swift:75-86, 157 and 238.
- **How it happens:** A long report with a line in the style Title and bold text for its section names. The Title gives level 0, so `levels` is `[0]`, not empty, and "There are no headings." is left out. The loop below skips 0. With nothing else wrong, the answer is "no accessibility problems found".
- **Why it isn't already handled:** The loop has `where level > 0`; the test for no headings doesn't.
- **Fix:** `if !levels.contains(where: { $0 > 0 }) && paragraphs.count > 15`.

### 19. None of the five text recognitions names a language, so writing that isn't English may lose its accents or be read as look-alike letters.

- **Severity:** MEDIUM. That no language is set is certain. What follows is from memory of Apple's documentation (the default is English, with automatic detection off) and needs a Mac to confirm.
- **Where:** PictureWords.swift:136-138; ScanReader.swift:17-19; ScreenOCR.swift:149-151; Readers.swift:195-197; ObjectFinder.swift:404.
- **How it happens:** Someone who uses the app in German, French or Spanish scans a letter: language correction works towards English words. A photo with a Greek, Russian or Chinese sign has its letters read as Latin ones, and that is said as "It says: ...".
- **Why it isn't already handled:** No code sets `recognitionLanguages` or `automaticallyDetectsLanguage`, and neither the changelog nor the tests mention it. The tests use English words.
- **Fix:** Set `automaticallyDetectsLanguage = true`, or the user's preferred languages followed by English, in one shared place. Compare with a German and a Russian page first.

## LOW

### 20. In a long talk about a picture, the note about its writing is the first thing cut.

- **Severity:** LOW. Certain by code.
- **Where:** PictureTalk.swift:86-90; OnDeviceAI.swift:138-156.
- **How it happens:** The note is put right after the picture, so it is the oldest text, and `trimmed` lets the newest win. With a window full of text (a note of 3,000 characters), its last sentence, "use only these words", goes once about 6,000 characters have been said; later the whole note goes. The model then answers freely with nothing to hold on to.
- **Why it isn't already handled:** `trimmed` knows no part that must stay.
- **Fix:** Put the note right before the last question, with the rule before the words.

### 21. Quitting while a recording is being saved can end the app before the movie is finished.

- **Severity:** LOW (a short moment, but the recording is lost). Likely.
- **Where:** ScreenRecorder.swift:153-161 and 240-251; AppDelegate.swift:1132.
- **How it happens:** Stop a recording and quit at once. `stopForQuit` checks `isRecording`, not `stopping`, and stops a second time. That throws, `report(.failure)` is set, the wait ends at once, and the app quits while the file is still being closed.
- **Why it isn't already handled:** `stop(saying:)` guards against this, and its comment says "the second stop would fail, and report a good recording as a bad one".
- **Fix:** When `stopping` is set, only wait for `reported`, without a second `stopCapture`.

### 22. Start Over, or a new original, during a long comparison is overrun by the old result.

- **Severity:** LOW. Certain by code; only for long texts.
- **Where:** TextTools.swift:128-134, 149-157 and 160-164.
- **How it happens:** Compare two texts of 10,000 words, press Start Over. "Starting over" is said, and seconds later the old list of changes appears and is spoken.
- **Why it isn't already handled:** The comment at line 142 covers only the reading of the clipboard.
- **Fix:** A counter raised by each step, checked before the result is shown.

### 23. In Research It, Return starts a second lookup while the first runs, and the slower answer wins.

- **Severity:** LOW. Certain by code.
- **Where:** Research.swift:155, 158 and 170-178.
- **How it happens:** Type a topic, press Return, change it, press Return again. The button is disabled while busy, Return isn't. If the first answer comes last, it replaces the second and is spoken.
- **Why it isn't already handled:** `busy` is tied to the button only.
- **Fix:** Keep the task, and cancel it when a new one starts.

### 24. The barcode reader overwrites the clipboard when the product's answer comes, up to 15 seconds after the scan.

- **Severity:** LOW. Certain by code.
- **Where:** Readers.swift:121-128.
- **How it happens:** Scan a tin, copy something else meanwhile, and the barcode's number replaces it. When a product is found, the number isn't even mentioned.
- **Why it isn't already handled:** QR codes are copied at once (line 77); products only with the answer.
- **Fix:** Copy the number at the scan, before the lookup.

### 25. In PDF pages turned on their side, headings are guessed from the length of the lines.

- **Severity:** LOW. Likely; needs a file to confirm.
- **Where:** AccessiblePDF.swift:340-348, 117-123 and 102-113.
- **How it happens:** For a page with a rotation of 90 or 270, the box of a line is given in the page's own, unturned space, so its "height" is the length of the line. Lines much longer than the middle one become headings, and at 270 the order is turned round.
- **Why it isn't already handled:** `page.rotation` is used nowhere in the file.
- **Fix:** Turn the boxes by `page.rotation` before making them relative to the page.

### 26. Make a File Accessible drops pages on which nothing could be read, and doesn't say so.

- **Severity:** LOW. Certain by code.
- **Where:** AccessiblePDF.swift:350-352, 366-370 and 459.
- **How it happens:** A PDF of ten pages, three of them full-page photos or too faint to read. The new PDF has seven, "Saved", "no accessibility problems found". The user can't know that pages are missing.
- **Why it isn't already handled:** `hasPictures` leaves out pages without text on purpose, as scans; that holds only when the scan could be read.
- **Fix:** Count the empty pages in `makeFromFile` and add a note with their numbers.

### 27. Of a TIFF with several pages, only one page is read.

- **Severity:** LOW. Likely, from how NSImage works; not tried.
- **Where:** ScanReader.swift:235-236; AccessiblePDF.swift:355-356.
- **How it happens:** Faxes and office scanners make TIFFs with one picture for each page. Both places take one `cgImage` of the file and say nothing about the rest.
- **Why it isn't already handled:** `.image` lets TIFF through, and only PDFs are read page by page.
- **Fix:** Go through `CGImageSourceGetCount` and recognize each picture.

## Read and found sound

Read in full: AutoDescribe, Pictures, PictureWords, PictureTalk, PictureActions, OnDeviceAI, Assistant, ScreenOCR, ObjectFinder, CameraTools, FaceCheck, ScanReader, Readers, DocReader, DocumentCheck, AccessiblePDF, Braille, TextTools, Research, LowVision, ScreenWatch, ScreenRecorder, ScreenText, AXTools. Beside them DoItForMe, Sparing, Announcer, ThreadRules, Net, the cursor part of SpeechTools, PictureTalkTests, and the changes since 73ec172 for AutoDescribe, Assistant, OnDeviceAI, Pictures, AXTools, Preferences and SettingsView (PictureWords, PictureTalk and PictureActions are new files). Nothing that the old code did was lost in the change.

No defect found in:

- **Automatic descriptions never reach the cloud.** They call `OnDeviceAI` directly.
- **Prompt injection to an action.** Only Do It for Me acts. A press is always confirmed, the control is named from the app itself, and checked again before it is pressed.
- **The memory of a picture's writing** in PictureTalk goes by the picture's data, so it can't be stale. One conversation holds one picture.
- **Cancelled descriptions**: the work is cancelled, and the cursor is asked for once more before speaking.
- **Camera**: every tool's stop path and time limit; FaceCheck's and ObjectFinder's left and right.
- **Screen OCR**: points and pixels, displays, and the check that the window is still there before a click.
- **Zip** reading of damaged files; HTML read without the network; the language added to a PDF.
- **liblouis**: 16-bit characters on both sides, buffer lengths, and one queue for all calls.
- **The request to Claude**: format, version, refusal and length limit.

Not covered, or not judgeable from code:

- What Apple's model really answers (findings 2, 5, 7, 9), and how fast VoiceOver answers (finding 12).
- Whether photos from a phone, turned by a mark in the file, reach the recognition upright (ScanReader.swift:235).
- Whether automatic descriptions start when Apple's model isn't ready yet at login: `AutoDescribe.update` runs only when a setting or the split changes.
- The tags of a saved PDF as VoiceOver reads them.
- The vendored liblouis itself, as asked.
