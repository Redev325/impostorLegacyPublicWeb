import flixel.addons.text.FlxTypeText;

import funkin.FunkinAssets;

using StringTools;

typedef DialogueCharacter =
{
	var name:String;
	var asset:String;
	var sound:String;
	var icon:String;
	var boxColor:FlxColor;
	var boxShadeColor:FlxColor;
	var animations:Array<AnimData>;
}

typedef AnimData =
{
	var anim:String;
	var name:String;
	var loop:Bool;
	var offsets:Array<Int>;
}

// Dialogue softcode!
public var hasDialogue:Bool = false;
public var hasDialogueAudio = true;

/**
 * Debug cutscene testing.
**/
public var repeatedCutscenes:Bool = false;

/**
 * other thingies
**/
public var videoCheckStory:Bool = true;

public var skippableVideo:Bool = true;
public var dialogueVideo:Dynamic;
public var skipText:FlxText; // skip dialogue video text
var bgFade:FlxSprite;
var box:RGBSprite;
var bubble:FlxSprite;
var bubble_old:FlxSprite;
var icon:HealthIcon;
var icon_old:HealthIcon;
var boxGroup:FlxSpriteGroup;
var swagDialogue:FlxTypeText;
var rtlDisplayText:FlxText;
var rtlWrapMeasure:FlxText;
var dropText:FlxText;
var dropText_old:FlxText;
var text_old:FlxText;
var dialogueList:Array<Dynamic>;
var curEmote:String = 'happy';
var curCharacter:String = 'bf';
var dialogueEnded:Bool = false;
var curIcon:String = 'bf';
var curSide:Int = 0;
var charMap:Map<String, Dynamic> = new haxe.ds.StringMap();
var blackYnot:FlxSprite;
var vidPlaying:Bool = false;
var dialogueAfter:Bool = false;
var rtlMode:Bool = false;
var rtlFullText:String = "";
var html5VideoCutsceneQueued:Bool = false;
public var dialogueUiReady:Bool = false;

#if html5
function addDialogueObject(obj:Dynamic):Void
{
	addToState(obj);
}
#else
function addDialogueObject(obj:Dynamic):Void
{
	add(obj);
}
#end

// dialogue portraits
var portrait:Array<FlxSprite> = [];

function onCreatePost()
{
	final PADDING = 15;
	skipText = new FlxText(PADDING, 0, FlxG.width - PADDING * 2, Lang.str('video_skip'));
	skipText.setFormat(Paths.font("liberbold.ttf"), 25, FlxColor.WHITE, Lang.hasSpecial('rightToLeft') ? 'right' : 'left', FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
	skipText.borderSize = 2;
	skipText.y = FlxG.height - skipText.height - (PADDING * (3 / 4));
	skipText.zIndex = 12;
}

function onVidEnd(?deferHtml5Handoff:Bool = true)
{
	// Caption helpers are shared across HScript files. A missing/unavailable
	// helper must never abort the video-to-dialogue handoff on HTML5.
	try
	{
		hideCaption();
	}
	catch (e:Dynamic)
	{
		trace('HTML5 caption cleanup skipped: ' + e);
	}
	vidPlaying = false;
	if (IS_HTML5)
	{
		// The DOM video has already been cleaned up by Html5Video.finish().
		// Keep the game cameras explicitly visible and defer the gameplay/dialogue
		// handoff to the next Flixel tick instead of mutating game state directly
		// from the browser's media-ended event.
		Html5Video.stop();
		dialogueVideo = null;
		camGame.visible = true;
		camHUD.visible = true;
		camOther.visible = true;
		skipText.visible = false;

		final handoff:Void->Void = function() {
			try
			{
				if (dialogueAfter && (PlayState.isStoryMode || !videoCheckStory))
				{
					// The first HTML5 Story Mode intro is launched directly from
					// PlayState. Clear any stale flag before the dialogue guard runs;
					// readDialogue() will set it again once it starts successfully.
					if (PlayState.isStoryMode && Paths.sanitize(PlayState.SONG?.song ?? '') == 'sussus-moogus')
						PlayState.seenCutscene = false;
					readDialogue();
				}
				else
					startCountdown();
			}
			catch (e:Dynamic)
			{
				trace('HTML5 post-cutscene handoff error: ' + e);
				try
				{
					if (dialogueAfter && PlayState.instance != null
						&& PlayState.instance.startHtml5DialogueFallbackForActiveScript(PlayState.SONG?.song))
					{
						PlayState.instance.reportHtml5Diagnostic('Recovered dialogue after the HTML5 video handoff failed.');
						return;
					}
				}
				catch (dialogueFallbackError:Dynamic)
				{
					trace('HTML5 post-cutscene dialogue fallback error: ' + dialogueFallbackError);
				}
				inCutscene = false;
				// Don't leave the initial no-op callback installed if dialogue
				// cannot be built: the song must still be allowed to start.
				PlayState.instance.songStartCallback = PlayState.instance.startCountdown;
				try startCountdown() catch (fallback:Dynamic) trace('HTML5 countdown fallback error: ' + fallback);
			}
		};
		if (deferHtml5Handoff)
			new FlxTimer().start(0, function(_) handoff());
		else
			handoff();
		return;
	}
	dialogueVideo.destroy();
	camGame.visible = true;
	skipText.visible = false;
	if (dialogueAfter && (PlayState.isStoryMode || !videoCheckStory))
		readDialogue();
	else
		startCountdown();
	if (blackYnot != null) FlxTween.tween(blackYnot, {alpha: 0}, 0.5, {onComplete: function() blackYnot.kill()});
}

/**
 * Dedicated completion path for the native HTML5 Sussus Moogus intro.
 * Bypass generic video-end Story Mode guards and open the dialogue directly.
 */
public function finishHtml5SussusMoogusIntro():Void
{
	dialogueUiReady = false;
	try hideCaption() catch (e:Dynamic) trace('HTML5 intro caption cleanup skipped: ' + e);
	vidPlaying = false;
	Html5Video.stop();
	dialogueVideo = null;
	camGame.visible = true;
	camHUD.visible = true;
	camOther.visible = true;
	if (skipText != null) skipText.visible = false;

	PlayState.seenCutscene = false;
	dialogueAfter = true;
	hasDialogue = false;
	dialogueEnded = false;
	try PlayState.instance?.reportHtml5DialoguePhase('Intro handoff entered finishHtml5SussusMoogusIntro') catch (phaseError:Dynamic) {}

	// Only called for the already-confirmed first Story Mode intro.
	final oldVideoCheckStory:Bool = videoCheckStory;
	videoCheckStory = false;
	try
	{
		readDialogue();
	}
	catch (e:Dynamic)
	{
		videoCheckStory = oldVideoCheckStory;
		throw e;
	}
	videoCheckStory = oldVideoCheckStory;
}

/**
 * Cleanup partial dialogue visuals if the first HTML5 intro handoff fails.
 * The native PlayState watchdog will then release the game into its countdown.
 */
public function abandonHtml5SussusMoogusIntro():Void
{
	dialogueUiReady = false;
	hasDialogue = false;
	vidPlaying = false;
	inCutscene = false;
	// FlxBasic.kill() does not necessarily stop drawing group members on
	// every HTML5 path. Explicitly hide and disable the partial objects so
	// failed dialogue setup cannot leave a floating portrait on the gameplay.
	try
	{
		if (bgFade != null)
		{
			bgFade.visible = false;
			bgFade.exists = false;
			bgFade.kill();
		}
	}
	catch (e:Dynamic) {}
	try
	{
		if (boxGroup != null)
		{
			boxGroup.visible = false;
			boxGroup.exists = false;
			for (member in boxGroup.members)
			{
				if (member == null) continue;
				member.visible = false;
				member.exists = false;
				member.kill();
			}
			boxGroup.kill();
		}
	}
	catch (e:Dynamic) {}
}

public function videoCutscene(?vid:String = 'sussus-moogus', ?dAfter:Bool, ?canSkip:Bool, ?onEnd:Void->Void, ?onFormat:Void->Void)
{
	if (IS_HTML5)
	{
		// Song script onLoad() can run before onCreatePost() has created skipText.
		// Defer the request one Flixel tick so the dialogue UI is initialized
		// before Html5Video's onReady callback calls textFade().
		if (skipText == null)
		{
			if (html5VideoCutsceneQueued) return;
			html5VideoCutsceneQueued = true;
			new FlxTimer().start(0, function(_) {
				html5VideoCutsceneQueued = false;
				videoCutscene(vid, dAfter, canSkip, onEnd, onFormat);
			});
			return;
		}

		// The HTML5 PlayState can also request the Sussus Moogus intro directly.
		// Ignore that duplicate once a video has actually started or is queued.
		if (dialogueVideo != null || vidPlaying) return;
		if ((videoCheckStory && !isStoryMode) || PlayState.seenCutscene)
		{
			startCountdown();
			return;
		}

		skippableVideo = (canSkip ?? true);
		dialogueAfter = (dAfter ?? true);
		if (!dialogueAfter) PlayState.seenCutscene = true;
		inCutscene = true;
		songStartCallback = () -> return Function_Stop;
		vidPlaying = false;
		// HTML5 uses a real DOM video layer with its own guaranteed-black backdrop.
		// Keep the Flixel game camera visible underneath it so the game is restored
		// automatically as soon as the DOM video is removed.
		final videoPath:String = resolveHtml5VideoPath(vid);
		dialogueVideo = videoPath;
		final ready:Void->Void = function() {
			vidPlaying = true;
			textFade();
			if (onFormat != null) onFormat();
		};
		final ended:Void->Void = function() {
			if (onEnd != null) onEnd();
			onVidEnd();
		};
		if (!Html5Video.play(videoPath, ready, ended, ended))
			onVidEnd();
		return;
	}

	if ((videoCheckStory && !isStoryMode) || PlayState.seenCutscene) return;
	songStartCallback = () -> return Function_Stop;
	skippableVideo = (canSkip ?? true);
	dialogueAfter = (dAfter ?? true);
	if (!dialogueAfter) PlayState.seenCutscene = true;
	blackYnot = new FlxSprite().makeScaledGraphic(FlxG.width + 3, FlxG.height, FlxColor.BLACK);
	blackYnot.camera = camOther;
	addDialogueObject(blackYnot);
	dialogueVideo = new FunkinVideoSprite();
	dialogueVideo.onFormat(() -> {
		vidPlaying = true;
		dialogueVideo.camera = camOther;
		dialogueVideo.setGraphicSize(0, FlxG.height);
		dialogueVideo.antialiasing = ClientPrefs.globalAntialiasing;
		dialogueVideo.updateHitbox();
		dialogueScreenCenter(dialogueVideo);
		camGame.visible = false;
		textFade();
	});
	addDialogueObject(dialogueVideo);
	if (onEnd != null) dialogueVideo.onEnd(onEnd);
	if (onFormat != null) dialogueVideo.onFormat(onFormat);
	dialogueVideo.onEnd(onVidEnd);
	if (dialogueVideo.load(Paths.video(Paths.sanitize(vid)))) dialogueVideo.delayAndStart();
	else
	{
		if (onEnd != null) onEnd();
		onVidEnd();
	}
}

public function textFade()
{
	if (!skippableVideo) return;
	
	skipText.visible = true;
	skipText.alpha = 0;
	FlxTween.tween(skipText, {alpha: .5}, 2, {ease: FlxEase.sineInOut});
	FlxTween.tween(skipText, {alpha: 0}, 3, {startDelay: 4, ease: FlxEase.sineInOut});
	
	skipText.camera = camOther;
	addDialogueObject(skipText);
}

/**
 * The most disgusting code of all time. Okay so like. Imagine this: We grab the character from data/dialogue/ and load it but ONLY if it already exists.
 * This code is really bad but nothing in this mod uses more than 3 characters for dialogue total so I don't care.
 * I have not tested if more than 3 work. Please don't do that.
**/
function speakerAnims(char:String = 'bf')
{
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims entered; character=' + char) catch (phaseError:Dynamic) {}
	#end
	// oh my fucking god dude
	var loadUp:Bool = false;
	
	var dialogueChar:DialogueCharacter;
	if (charMap.exists(char))
	{
		dialogueChar = charMap.get(char);
	}
	else
	{
		#if html5
		var rawDialogueChar:Null<String> = getHtml5DialogueCharacter(char);
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims asset lookup returned; found=' + (rawDialogueChar != null) + ', character=' + char) catch (phaseError:Dynamic) {}
		#end
		if (rawDialogueChar == null)
		{
			return portrait[curSide];
		}
		dialogueChar = FunkinAssets.parseJson5(rawDialogueChar);
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims parsed character data; valid=' + (dialogueChar != null)) catch (phaseError:Dynamic) {}
		#end
		#else
		var path:String = Paths.getPath('data/dialogue/' + char + '.json', null, PathsTestMode.NORMAL);
		dialogueChar = FunkinAssets.parseJson5(FunkinAssets.getContent(path));
		#end
		if (dialogueChar == null)
		{
			#if html5
			try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims parsed null character data; returning current portrait') catch (phaseError:Dynamic) {}
			#end
			return portrait[curSide];
		}
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims about to cache parsed character data') catch (phaseError:Dynamic) {}
		#end
		// Character caching is only an optimization. Some HScript/JavaScript
		// combinations can fail when writing a Haxe StringMap; do not let that
		// optional cache operation abort creation of the dialogue portrait.
		#if html5
		var cacheWriteSucceeded:Bool = false;
		try
		{
			charMap.set(char, dialogueChar);
			cacheWriteSucceeded = true;
		}
		catch (cacheError:Dynamic)
		{
			try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims character cache write failed; continuing without cache: ' + Std.string(cacheError)) catch (phaseError:Dynamic) {}
		}
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims cache write finished; succeeded=' + cacheWriteSucceeded) catch (phaseError:Dynamic) {}
		#else
		charMap[char] = dialogueChar;
		#end
		loadUp = true;
	}
	
	curSide = dialogueChar.side;
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims read side=' + curSide) catch (phaseError:Dynamic) {}
	#end
	curSound = dialogueChar.sound;
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims read sound=' + curSound) catch (phaseError:Dynamic) {}
	#end
	curIcon = dialogueChar.icon;
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims read icon=' + curIcon) catch (phaseError:Dynamic) {}
	#end
	final primaryBoxColor:Int = dialogueColorFromString(dialogueChar.boxColor);
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims parsed primary box color') catch (phaseError:Dynamic) {}
	#end
	final shadeBoxColor:Int = dialogueColorFromString(dialogueChar.boxShadeColor);
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims parsed shade box color') catch (phaseError:Dynamic) {}
	#end
	box.rgbGraphics.setColors([primaryBoxColor, 0xFF666666, shadeBoxColor]);
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims applied dialogue box colors') catch (phaseError:Dynamic) {}
	#end
	
	var who:FunkinSprite = portrait[curSide];
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims selected portrait; null=' + (who == null) + ', loadUp=' + loadUp) catch (phaseError:Dynamic) {}
	#end
	if (loadUp)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims before portrait atlas load; asset=' + dialogueChar.asset) catch (phaseError:Dynamic) {}
		#end
		who.loadAtlas('ui/dialogue/characters/${dialogueChar.asset}');
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims portrait atlas loaded') catch (phaseError:Dynamic) {}
		#end
		
		for (b in dialogueChar.animations)
		{
			#if html5
			try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims animation entry=' + b.anim) catch (phaseError:Dynamic) {}
			#end
			if (b.loop)
			{
				who.addOffset('${b.anim}-loop', b.offsets[0], b.offsets[1]);
				who.addAnimByPrefix('${b.anim}-loop', b.name, b.fps ?? 24, true);
			}
			
			who.addAnimByPrefix(b.anim, b.name, b.fps ?? 24, b.reset ?? true);
			who.addOffset(b.anim, b.offsets[0], b.offsets[1]);
		}
		
		who.animation.onFinish.add(function(anim:String) {
			if (who.hasAnim('$anim-loop')) who.playAnim('$anim-loop', true);
		});
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims all portrait animations registered') catch (phaseError:Dynamic) {}
		#end
	}
	
	boxChar = Lang.str(dialogueChar.name, dialogueChar.name);
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('speakerAnims completed character setup; portrait remains in shared portrait array') catch (phaseError:Dynamic) {}
	#end
	// Do not return the FlxSprite through a nested HScript function call on
	// HTML5. The caller can safely read portrait[curSide] from shared state.
	#if !html5
	return who;
	#end
}

/**
	* Hm.
	`oldToo` > Refresh old?
**/
function refreshDialogue(?oldToo = false)
{
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue entered; listLength=' + (dialogueList == null ? -1 : dialogueList.length)) catch (phaseError:Dynamic) {}
	#end
	if (dialogueList == null || dialogueList.length == 0)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue found no lines; ending dialogue') catch (phaseError:Dynamic) {}
		#end
		dialogueEnded = true;
		goodBialogue();
		return;
	}
	
	if (oldToo)
	{
		if (bubble_old.alpha != 1)
		{
			for (i in [dropText_old, text_old, icon_old, bubble_old])
			{
				i.alpha = 1;
			}
		}
		dropText_old.text = dropText.text;
		text_old.text = rtlMode ? formatArabicDialogueText(rtlFullText) : swagDialogue.text;
		if (rtlMode) Lang.arabicTextFix(text_old);
		icon_old.changeIcon(curIcon);
		text_old.scale.y = getSquish(text_old);
		text_old.updateHitbox();
		FlxG.sound.play(Paths.sound('clickText'), 0.8);
	}
	
	dialogueEnded = false;
	
	// HScript values coming from URLLoader/cached text are Dynamic. Normalize
	// the entry to a real String before any StringTools/indexOf operation so a
	// malformed or missing line can never become an undefined JavaScript value.
	var rawEntry:Dynamic = dialogueList[0];
	var entry:String = rawEntry == null ? '' : Std.string(rawEntry).trim();
	
	while (entry.length == 0 && dialogueList.length > 1)
	{
		dialogueList.shift();
		rawEntry = dialogueList[0];
		entry = rawEntry == null ? '' : Std.string(rawEntry).trim();
	}
	
	if (entry.length == 0)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue found only empty lines; ending dialogue') catch (phaseError:Dynamic) {}
		#end
		dialogueList.resize(0);
		goodBialogue();
		return;
	}
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue normalized first entry; length=' + entry.length + ', prefix=' + entry.substr(0, entry.length > 48 ? 48 : entry.length)) catch (phaseError:Dynamic) {}
	#end
	
	var splitName:Array<String> = entry.split(":");
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue split first entry; fields=' + splitName.length) catch (phaseError:Dynamic) {}
	#end
	if (splitName.length < 3)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue discarded malformed first entry; fields=' + splitName.length) catch (phaseError:Dynamic) {}
		#end
		// Ignore malformed dialogue entries instead of indexing missing speaker,
		// emote, or text fields.
		dialogueList.shift();
		refreshDialogue(oldToo);
		return;
	}
	
	curCharacter = Std.string(splitName[1]).trim();
	if (curCharacter.length == 0) curCharacter = 'bf';
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue parsed character=' + curCharacter) catch (phaseError:Dynamic) {}
	#end
	
	curEmote = Std.string(splitName[2]).trim();
	if (curEmote.length == 0) curEmote = 'neutral';
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue parsed emote=' + curEmote) catch (phaseError:Dynamic) {}
	#end
	
	// Never let a missing HTML5 portrait/audio asset prevent the dialogue
	// box and text from appearing. The original desktop script assumes all
	// dialogue assets are synchronous; the web build cannot make that assumption.
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue before v4SpeakerShit') catch (phaseError:Dynamic) {}
	#end
	try
	{
		v4SpeakerShit();
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue v4SpeakerShit returned') catch (phaseError:Dynamic) {}
		#end
	}
	catch (e:Dynamic)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue v4SpeakerShit threw: ' + Std.string(e)) catch (phaseError:Dynamic) {}
		#end
		trace('HTML5 dialogue speaker setup failed: ' + e);
		curSide = 0;
		curSound = 'red';
		curIcon = 'red';
		boxChar = Lang.str('red', 'Red');
		dropText.text = boxChar;
		try
		{
			icon.changeIcon(curIcon);
		}
		catch (iconError:Dynamic)
		{
			trace('HTML5 dialogue icon fallback failed: ' + iconError);
		}
	}
	
	var textStart:Int = curCharacter.length + 3 + curEmote.length;
	var dialogueText:String = textStart < entry.length ? entry.substr(textStart).trim() : '';
	
	// Use String.indexOf instead of StringTools.contains here. The HTML5
	// HScript runtime does not expose StringTools.contains through reflection.
	var isLocalizationKey:Bool = dialogueText != null && dialogueText.indexOf('dialogue_') >= 0;
	var localizedLine:Null<String> = dialogueText;
	if (isLocalizationKey)
	{
		try
		{
			localizedLine = Lang.str(dialogueText);
		}
		catch (localizationError:Dynamic)
		{
			#if html5
			try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue localization lookup failed; using key text: ' + Std.string(localizationError)) catch (phaseError:Dynamic) {}
			#end
			localizedLine = dialogueText;
		}
	}
	var line:String = localizedLine ?? dialogueText;
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue speaker ready; side=' + curSide + ', character=' + curCharacter + ', textLength=' + line.length) catch (phaseError:Dynamic) {}
	#end
	
	if (rtlMode)
	{
		rtlFullText = line;
		rtlDisplayText.text = line;
	}
	swagDialogue.text = line;
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue assigned first dialogue text; about to measure text') catch (phaseError:Dynamic) {}
	#end
	#if html5
	// Do not inspect textField.textHeight or write FlxTypeText.scale from the
	// synchronous post-video HScript callback. On HTML5 those reflected text
	// metrics can abort initialization before the dialogue-ready flag is set.
	// FlxText defaults to scale 1, which is safe for the first dialogue line.
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue skipped first-frame text measurement on HTML5') catch (phaseError:Dynamic) {}
	#else
	try
	{
		swagDialogue.scale.y = getSquish(swagDialogue);
	}
	catch (scaleError:Dynamic)
	{
		swagDialogue.scale.y = 1;
	}
	#end
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue text fields assigned and first-frame scaling handled') catch (phaseError:Dynamic) {}
	#end
	if (rtlMode)
	{
		rtlDisplayText.scale.y = swagDialogue.scale.y;
		rtlDisplayText.text = '';
	}
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue before typewriter resetText') catch (phaseError:Dynamic) {}
	#end
	try
	{
		swagDialogue.resetText(line);
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue typewriter resetText completed') catch (phaseError:Dynamic) {}
		#end
		swagDialogue.start(0.05, true);
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue typewriter started') catch (phaseError:Dynamic) {}
		#end
	}
	catch (typewriterError:Dynamic)
	{
		// The text itself is already assigned and remains readable even if
		// FlxTypeText cannot initialize its HTML5 animation.
		swagDialogue.visible = true;
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue typewriter failed; keeping static text visible: ' + Std.string(typewriterError)) catch (phaseError:Dynamic) {}
		#end
	}
	
	var who = portrait[curSide];
	
	try
	{
		// FlxTypedSignal.removeAll is not reflected into HTML5 HScript.
		// Avoid calling it from the interpreter; one-shot listeners are added
		// below and safely expire when their animation loop fires.
		#if !html5
		who.animation.onLoop.removeAll();
		#end
		who.playAnim(curEmote);
	}
	catch (e:Dynamic)
	{
		trace('HTML5 dialogue portrait animation setup failed: ' + e);
		try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue portrait animation setup failed: ' + Std.string(e)) catch (phaseError:Dynamic) {}
	}
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue portrait animation setup finished') catch (phaseError:Dynamic) {}
	#end
	
	swagDialogue.completeCallback = function() {
		dialogueEnded = true;
		if (rtlMode)
		{
			rtlDisplayText.text = formatArabicDialogueText(rtlFullText);
			Lang.arabicTextFix(rtlDisplayText);
		}
		
		who.animation.onLoop.addOnce(function(anim:String) {
			if (who.animation.exists(anim + '-loop'))
			{
				who.animation.play(anim + '-loop', true);
			}
			else
			{
				who.animation.pause();
			}
		});
	};
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue completion callback configured') catch (phaseError:Dynamic) {}
	#end
	
	dialogueList.shift();
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('refreshDialogue finished; remainingLines=' + dialogueList.length) catch (phaseError:Dynamic) {}
	#end
}

/**
 * Let us grab this shit at once!
**/
function v4SpeakerShit()
{
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('v4SpeakerShit entered; character=' + curCharacter) catch (phaseError:Dynamic) {}
	#end
	speakerAnims(curCharacter);
	// speakerAnims updates curSide and the portrait array directly. Reading the
	// selected sprite here avoids an object return across the HTML5 HScript call.
	var speaker:FlxSprite = portrait[curSide];
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('v4SpeakerShit speaker lookup returned; null=' + (speaker == null) + ', side=' + curSide) catch (phaseError:Dynamic) {}
	#end
	swagDialogue.sounds = [FlxG.sound.load(Paths.sound('dialogue/' + curSound), 0.6)];
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('v4SpeakerShit sound assignment completed') catch (phaseError:Dynamic) {}
	#end
	dropText.text = boxChar;
	icon.changeIcon(curIcon);
	#if html5
	try PlayState.instance?.reportHtml5DialoguePhase('v4SpeakerShit text and icon setup completed') catch (phaseError:Dynamic) {}
	#end
	
	if (!speaker.visible)
	{
		speaker.visible = true;
		switch (speaker)
		{
			case portrait[2]:
				FlxTween.tween(speaker, {alpha: 1, x: 865}, 0.5, {ease: FlxEase.quadInOut});
			case portrait[0]:
				FlxTween.tween(speaker, {alpha: 1, x: 247}, 0.5, {ease: FlxEase.quadInOut});
			case portrait[1]:
				FlxTween.tween(speaker, {alpha: 1, y: 148}, 0.5, {ease: FlxEase.quadInOut});
		}
	}
}

/** 
 * Run this function to read the songs/SONG_NAME/dialogue.txt file
**/
/**
 * Compatibility helper used by older V5 song scripts.
 * Returns the HTML5-cached dialogue for the active song when available.
 */
public function getHudV5SongDialogue(?song:String):Null<String>
{
	final activeSong:String = song ?? PlayState.SONG?.song ?? '';
	final safeSong:String = Paths.sanitize(activeSong);
	#if html5
	return getHtml5SongDialogue(safeSong);
	#else
	final txtPath:String = Paths.getPath('songs/' + safeSong + '/dialogue.txt', null, PathsTestMode.NORMAL);
	return FunkinAssets.exists(txtPath, TEXT) ? FunkinAssets.getContent(txtPath) : null;
	#end
}

function getSussusMoogusDialogueFallback():String
{
	return ':red:sad:dialogue_moogus0\n'
		+ ':bf:neutral:dialogue_moogus1\n'
		+ ':gf:suspect:dialogue_moogus2\n'
		+ ':gf:suspect:dialogue_moogus3\n'
		+ ':gf:q:dialogue_moogus4\n'
		+ ':bf:neutral:dialogue_moogus5\n'
		+ ':bf:q:dialogue_moogus6\n'
		+ ':red:sad:dialogue_moogus7\n'
		+ ':gf:happy:dialogue_moogus8\n'
		+ ':gf:mad:dialogue_moogus9\n'
		+ ':red:neutral:dialogue_moogus10\n'
		+ ':bf:happy:dialogue_moogus11\n'
		+ ':red:happy:dialogue_moogus12\n'
		+ ':red:happy:dialogue_moogus13\n'
		+ ':bf:neutral:dialogue_moogus14';
}

public function readDialogue()
{
	try PlayState.instance?.reportHtml5DialoguePhase('readDialogue entered; activeSong=' + (PlayState.SONG?.song ?? 'unknown')) catch (phaseError:Dynamic) {}
	final forceFirstSongIntroDialogue:Bool = dialogueAfter && !vidPlaying && PlayState.isStoryMode
		&& (Paths.sanitize(PlayState.SONG?.song ?? '').toLowerCase() == 'sussus-moogus');
	try PlayState.instance?.reportHtml5DialoguePhase('readDialogue gate state; videoCheckStory=' + videoCheckStory + ', storyMode=' + PlayState.isStoryMode + ', seenCutscene=' + PlayState.seenCutscene + ', dialogueAfter=' + dialogueAfter + ', vidPlaying=' + vidPlaying + ', forceIntro=' + forceFirstSongIntroDialogue) catch (phaseError:Dynamic) {}
	// The native HTML5 intro has already completed before this special handoff.
	// A stale seenCutscene flag must not silently skip its required dialogue.
	if (forceFirstSongIntroDialogue) PlayState.seenCutscene = false;
	if (((videoCheckStory && !PlayState.isStoryMode) || PlayState.seenCutscene) && !forceFirstSongIntroDialogue)
	{
		try PlayState.instance?.reportHtml5DialoguePhase('readDialogue exited at story/cutscene guard; videoCheckStory=' + videoCheckStory + ', storyMode=' + PlayState.isStoryMode + ', seenCutscene=' + PlayState.seenCutscene + ', forceIntro=' + forceFirstSongIntroDialogue) catch (phaseError:Dynamic) {}
		startCountdown();
		return;
	}
	dialogueUiReady = false;
	var activeSong:String = PlayState.SONG?.song ?? '';
	var safeSong:String = Paths.sanitize(activeSong);
	final normalizedSong:String = StringTools.replace(StringTools.replace(activeSong.toLowerCase().trim(), ' ', '-'), '_', '-');
	final isSussusMoogus:Bool = safeSong.toLowerCase() == 'sussus-moogus' || normalizedSong == 'sussus-moogus';
	try PlayState.instance?.reportHtml5DialoguePhase('readDialogue passed guard; normalizedSong=' + normalizedSong + ', safeSong=' + safeSong) catch (phaseError:Dynamic) {} 
	#if html5
	var cachedDialogue:Null<String> = getHtml5SongDialogue(safeSong);
	// Sussus Moogus must still have its real dialogue even when an older
	// browser cache/build is missing the tiny dialogue.txt asset. Keep the
	// source file authoritative when available, with this exact source-text
	// fallback as a last-resort HTML5 safety net.
	if ((cachedDialogue == null || cachedDialogue.trim().length == 0) && isSussusMoogus)
	{
		cachedDialogue = ':red:sad:dialogue_moogus0\n'
			+ ':bf:neutral:dialogue_moogus1\n'
			+ ':gf:suspect:dialogue_moogus2\n'
			+ ':gf:suspect:dialogue_moogus3\n'
			+ ':gf:q:dialogue_moogus4\n'
			+ ':bf:neutral:dialogue_moogus5\n'
			+ ':bf:q:dialogue_moogus6\n'
			+ ':red:sad:dialogue_moogus7\n'
			+ ':gf:happy:dialogue_moogus8\n'
			+ ':gf:mad:dialogue_moogus9\n'
			+ ':red:neutral:dialogue_moogus10\n'
			+ ':bf:happy:dialogue_moogus11\n'
			+ ':red:happy:dialogue_moogus12\n'
			+ ':red:happy:dialogue_moogus13\n'
			+ ':bf:neutral:dialogue_moogus14';
		trace('HTML5 Sussus Moogus dialogue.txt fallback activated');
	}
	if (cachedDialogue != null)
		dialogueList = cachedDialogue.length > 0 ? cachedDialogue.split("\n") : [];
	else
		dialogueList = [];
	#else
	var txt = Paths.getPath('songs/' + safeSong + '/dialogue.txt', null, PathsTestMode.NORMAL);
	dialogueList = CoolUtil.coolTextFile(txt);
	#end
	try PlayState.instance?.reportHtml5DialoguePhase('dialogueList loaded; lineCount=' + dialogueList.length + ', hasText=' + (cachedDialogue != null)) catch (phaseError:Dynamic) {}
	if (dialogueList.length == 0 && isSussusMoogus)
	{
		// Last-resort built-in first-song dialogue if its cached text is empty.
		dialogueList = getSussusMoogusDialogueFallback().split("\n");
		try PlayState.instance?.reportHtml5DialoguePhase('dialogueList empty; forced built-in Sussus Moogus dialogue; lineCount=' + dialogueList.length) catch (phaseError:Dynamic) {}
	}
	if (dialogueList.length == 0)
	{
		try PlayState.instance?.reportHtml5DialoguePhase('readDialogue exited because dialogueList is empty; safeSong=' + safeSong) catch (phaseError:Dynamic) {}
		try PlayState.instance?.reportHtml5Diagnostic('readDialogue exited with zero lines for song ' + safeSong) catch (diagnosticError:Dynamic) {}
		startCountdown();
		return;
	}
	
	inCutscene = true;
	
	songStartCallback = () -> {
		return Function_Stop;
	}
	if (!repeatedCutscenes) PlayState.seenCutscene = true;
	var naughty:Bool = true;
	hasDialogue = true;
	try PlayState.instance?.reportHtml5DialoguePhase('dialogue data accepted; beginning UI construction; lineCount=' + dialogueList.length) catch (phaseError:Dynamic) {}
	
	// For some stuff like Arabic
	var rightLeft = Lang.hasSpecial('rightToLeft');
	var gLtR:FlxTextAlign = (rightLeft ? FlxTextAlign.RIGHT : FlxTextAlign.LEFT);
	rtlMode = rightLeft;
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 1: language settings resolved; RTL=' + rightLeft) catch (phaseError:Dynamic) {}
	
	var textX:Float = rightLeft ? 300 : 350; // 325.85
	
	// trace('Loading dialogue at ' + txt);
	if (hasDialogueAudio)
	{
		var dialogueMusic:Null<Dynamic> = null;
		#if html5
		// A missing or temporarily unavailable dialogue track must not abort
		// readDialogue() before the dialogue UI is created.
		try
		{
			final dialogueMusicPath:String = 'assets/music/dialogue/' + safeSong + '.ogg';
			dialogueMusic = FunkinAssets.getSoundUnsafe(dialogueMusicPath);
			if (dialogueMusic != null)
			{
				// Use the audio frontend's volume argument instead of HScript property
				// reflection on FlxSound.volume, which is unreliable on JavaScript.
				funkin.audio.FunkinSound.playMusic(dialogueMusic, 0.8);
			}
		}
		catch (e:Dynamic)
		{
			trace('HTML5 dialogue music could not start; continuing without it: ' + e);
		}
		#else
		dialogueMusic = Paths.music('dialogue/' + safeSong);
		if (dialogueMusic != null) FlxG.sound.playMusic(dialogueMusic);
		FlxG.sound.music.volume = 0;
		FlxTween.tween(FlxG.sound.music, {volume: 0.8}, 1);
		#end
	}
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 2: dialogue audio setup passed') catch (phaseError:Dynamic) {}

	#if html5
	// Original Impostor HScript dialogue is the only dialogue presenter.
	try PlayState.instance?.reportHtml5DialoguePhase('Original HScript dialogue UI selected; temporary presenter disabled') catch (phaseError:Dynamic) {}
	#end

	bgFade = new FlxSprite(-200, -200).makeScaledGraphic(Std.int(FlxG.width * 1.3), Std.int(FlxG.height * 1.3), 0xFFFFFFFF);
	bgFade.camera = camHUD;
	bgFade.alpha = 0;
	addDialogueObject(bgFade);
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 3: background fade added') catch (phaseError:Dynamic) {}
	
	FlxTween.tween(bgFade, {alpha: 0.35}, 0.8, {ease: FlxEase.circIn});
	
	// Create the box group.
	boxGroup = new FlxSpriteGroup();
	boxGroup.camera = camHUD;
	addDialogueObject(boxGroup);
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 4: dialogue sprite group created') catch (phaseError:Dynamic) {}
	
	// Dialgoue box
	box = new funkin.objects.RGBSprite(0, 431).loadGraphic(Paths.image('ui/dialogue/dialogueBox'));
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 5: dialogue box graphic loaded') catch (phaseError:Dynamic) {}
	dialogueScreenCenter(box, FlxAxes.X);
	box.x = Math.round(box.x);
	box.rgbGraphics.setColors([0xFFFF1515, 0xFF666666, 0xFF7D0058]);
	
	var port0:FunkinSprite = new FunkinSprite(196.85, 251);
	port0.updateHitbox();
	port0.visible = false;
	port0.alpha = 0;
	
	var port1:FunkinSprite = new FunkinSprite(206.85, 198);
	port1.frames = Paths.getSparrowAtlas('ui/dialogue/characters/gf');
	port1.updateHitbox();
	dialogueScreenCenter(port1, FlxAxes.X);
	port1.visible = false;
	port1.alpha = 0;
	
	// portrait right
	var port2:FunkinSprite = new FunkinSprite(864.75 + 50, 216);
	port2.updateHitbox();
	port2.visible = false;
	port2.alpha = 0;
	
	portrait.push(boxGroup.add(port0));
	portrait.push(boxGroup.add(port1));
	portrait.push(boxGroup.add(port2));
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 6: character portraits created') catch (phaseError:Dynamic) {}
	
	boxGroup.add(box);
	
	bubble = new FlxSprite(355.85, 496).loadGraphic(Paths.image('ui/dialogue/bubble'));
	bubble_old = new FlxSprite(355.85, 616 /* thats just, evil. oh my god ... */).loadGraphic(Paths.image('ui/dialogue/bubble'));
	for (i in [bubble, bubble_old])
	{
		dialogueScreenCenter(i, FlxAxes.X);
		i.x = Math.round(i.x + 18.5); // fuck it
		boxGroup.add(i);
	}
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 7: dialogue bubbles loaded') catch (phaseError:Dynamic) {}
	
	icon = new HealthIcon('red', false);
	icon.setPosition(rightLeft ? 920 : 220, (bubble.getMidpoint().y - 75));
	icon.setGraphicSize(Std.int(icon.width * 0.7));
	icon.updateHitbox();
	boxGroup.add(icon);
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 8: character icon created') catch (phaseError:Dynamic) {}
	
	swagDialogue = new FlxTypeText(textX, 0, Std.int(FlxG.width * 0.5), "", 28);
	swagDialogue.setFormat(Paths.font("liber.ttf"), 26, FlxColor.BLACK, gLtR);
	swagDialogue.visible = !rightLeft;
	
	dropText = new FlxText(textX, 495, Std.int(FlxG.width * 0.5), "", 28);
	dropText.setFormat(Paths.font("liberbold.ttf"), Lang.hasSpecial('smallerDialogue') ? 20 : 30, FlxColor.WHITE, gLtR, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
	dropText.borderSize = 2;
	boxGroup.add(dropText);
	swagDialogue.y = dropText.y + 30;
	
	boxGroup.add(swagDialogue);
	rtlDisplayText = new FlxText(textX, swagDialogue.y, Std.int(FlxG.width * 0.5), "", 28);
	rtlDisplayText.setFormat(Paths.font("liber.ttf"), 26, FlxColor.BLACK, gLtR);
	rtlDisplayText.textField.wordWrap = true;
	rtlDisplayText.textField.multiline = true;
	rtlDisplayText.visible = rightLeft;
	boxGroup.add(rtlDisplayText);
	rtlWrapMeasure = new FlxText(textX, swagDialogue.y, Std.int(FlxG.width * 0.5), "", 28);
	rtlWrapMeasure.setFormat(Paths.font("liber.ttf"), 26, FlxColor.BLACK, gLtR);
	rtlWrapMeasure.textField.wordWrap = true;
	rtlWrapMeasure.textField.multiline = true;
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 9: primary dialogue text fields created') catch (phaseError:Dynamic) {}
	
	// old version of everything
	icon_old = new HealthIcon('red', false);
	icon_old.setPosition(icon.x, (bubble.getMidpoint().y - 75) + 120.8);
	icon_old.setGraphicSize(icon.width);
	icon_old.updateHitbox();
	icon_old.flipX = icon.flipX = rightLeft;
	boxGroup.add(icon_old);
	
	dropText_old = new FlxText(textX, 623 - 9, Std.int(FlxG.width * 0.5), "", 28);
	dropText_old.setFormat(Paths.font("liberbold.ttf"), dropText.size, FlxColor.WHITE, gLtR, FlxTextBorderStyle.OUTLINE, FlxColor.BLACK);
	dropText_old.borderSize = 2;
	boxGroup.add(dropText_old);
	
	text_old = new FlxText(textX, 671 - 21, Std.int(FlxG.width * 0.5), "", 28);
	text_old.setFormat(Paths.font("liber.ttf"), 26, FlxColor.BLACK, gLtR);
	boxGroup.add(text_old);
	
	for (i in [dropText_old, text_old, icon_old, bubble_old, box, icon, bubble])
	{
		i.alpha = 0.001;
	}
	// boxGroup.visible = false;
	
	for (obj in [swagDialogue, rtlDisplayText, rtlWrapMeasure, text_old])
	{
		obj._defaultFormat.leading = (Lang.getFlag('dialogueLeading') ?? 0);
		dialogueUpdateDefaultFormat(obj);
	}
	try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 10: legacy dialogue text fields and formats created') catch (phaseError:Dynamic) {}
	
#if html5
	// Do not depend on FlxTimer.wait() to reveal the first dialogue line after
	// the DOM video callback. Make the first line visible synchronously.
	try
	{
		box.alpha = 1;
		bubble.alpha = 1;
		icon.alpha = 1;
		try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 11: about to refresh first dialogue line') catch (phaseError:Dynamic) {}
		refreshDialogue();
		try PlayState.instance?.reportHtml5DialoguePhase('UI checkpoint 12: refreshDialogue returned') catch (phaseError:Dynamic) {}
		dialogueUiReady = true;
		try PlayState.instance?.markHtml5DialogueUiReady('refreshDialogue completed; first line=' + (dropText.text ?? '')) catch (phaseError:Dynamic) {}
	}
	catch (e:Dynamic)
	{
		dialogueUiReady = false;
		final message:String = 'ORIGINAL DIALOGUE UI INITIALIZATION FAILED for ' + (PlayState.SONG?.song ?? 'unknown song') + ': ' + Std.string(e);
		trace(message);

		// Keep the original V4 dialogue as the primary UI. Only switch to the
		// DOM/Flixel HTML5 presenter when that UI fails during initialization.
		var fallbackStarted:Bool = false;
		try
		{
			if (bgFade != null)
			{
				bgFade.visible = false;
				bgFade.exists = false;
				bgFade.kill();
			}
			if (boxGroup != null)
			{
				boxGroup.visible = false;
				boxGroup.exists = false;
				boxGroup.kill();
			}
			if (PlayState.instance != null)
				fallbackStarted = PlayState.instance.startHtml5DialogueFallbackForActiveScript(safeSong);
		}
		catch (fallbackError:Dynamic)
		{
			trace('Original dialogue fallback could not start: ' + Std.string(fallbackError));
		}
		if (fallbackStarted)
		{
			try PlayState.instance?.reportHtml5Diagnostic(message + ' Native HTML5 dialogue presenter took over.') catch (diagnosticError:Dynamic) {}
			return;
		}

		try
		{
			PlayState.instance?.reportHtml5Diagnostic(message);
			PlayState.instance?.reportHtml5DialoguePhase('Original dialogue UI exception: ' + Std.string(e));
			PlayState.instance?.showHtml5FreezeDiagnostics(message);
		}
		catch (diagnosticError:Dynamic)
		{
			trace('Could not display original dialogue error overlay: ' + Std.string(diagnosticError));
		}
	}
#else
	FlxTimer.wait(0.5, function() {
		try
		{
			box.alpha = 1;
			bubble.alpha = 1;
			icon.alpha = 1;
			refreshDialogue();
			dialogueUiReady = true;
		}
		catch (e:Dynamic)
		{
			dialogueUiReady = false;
			final message:String = 'Dialogue UI initialization exception for ' + (PlayState.SONG?.song ?? 'unknown song') + ': ' + Std.string(e);
			trace('Dialogue UI initialization failed: ' + e);
		}
	});
#end

#if html5
	// Keep a watchdog for a genuine synchronous UI initialization failure.
	new FlxTimer().start(2.5, function(_) {
		if (!hasDialogue || dialogueUiReady) return;
		final reason:String = 'Dialogue UI for ' + (PlayState.SONG?.song ?? 'unknown song') + ' did not initialize within 2.5 seconds.';
		try
		{
			if (bgFade != null)
			{
				bgFade.visible = false;
				bgFade.exists = false;
				bgFade.kill();
			}
			if (boxGroup != null)
			{
				boxGroup.visible = false;
				boxGroup.exists = false;
				boxGroup.kill();
			}
			if (PlayState.instance != null
				&& PlayState.instance.startHtml5DialogueFallbackForActiveScript(PlayState.SONG?.song))
			{
				PlayState.instance.reportHtml5Diagnostic(reason + ' Native HTML5 dialogue presenter recovered the conversation.');
				return;
			}
			PlayState.instance?.reportHtml5Diagnostic(reason);
			PlayState.instance?.showHtml5FreezeDiagnostics(reason);
		}
		catch (e:Dynamic)
		{
			trace('Could not show HTML5 dialogue diagnostics: ' + e);
		}
	});
#end
}

function getAtt(ac:String)
{
	final special:Null<Array<String>> = Lang.current?.special;
	return special != null && ac != null && special.contains(ac);
}

function formatArabicDialogueText(source:String):String
{
	if (!rtlMode || source == null || source.length < 1 || rtlWrapMeasure == null) return source;
	
	var wrappedLines:Array<String> = [];
	for (paragraph in source.split("\n"))
	{
		if (paragraph.trim().length < 1)
		{
			wrappedLines.push("");
			continue;
		}
		
		var words = paragraph.split(" ");
		var currentLine:String = "";
		for (i in 0...words.length)
		{
			var word = words[words.length - 1 - i];
			var candidate = (currentLine.length > 0) ? (word + " " + currentLine) : word;
			rtlWrapMeasure.text = candidate;
			if (currentLine.length > 0 && rtlWrapMeasure.textField.numLines > 1)
			{
				wrappedLines.unshift(currentLine);
				currentLine = word;
			}
			else currentLine = candidate;
		}
		wrappedLines.unshift(currentLine);
	}
	rtlWrapMeasure.text = "";
	return wrappedLines.join("\n");
}

/** 
 * Get dialogue squish to fit with text box.
**/
function getSquish(text)
{
	// HTML5 text metrics can be unavailable during the first synchronous
	// render tick. Keep the dialogue usable rather than aborting the UI setup.
	try
	{
		if (text == null || text.textField == null) return 1;
		var measuredHeight:Float = text.textField.textHeight;
		if (measuredHeight <= 0) return 1;
		var scale:Float = 67 / measuredHeight;
		return scale < 1 ? scale : 1;
	}
	catch (squishError:Dynamic)
	{
		#if html5
		try PlayState.instance?.reportHtml5DialoguePhase('getSquish measurement unavailable; using scale 1: ' + Std.string(squishError)) catch (phaseError:Dynamic) {}
		#end
		return 1;
	}
}

/** 
 * Ran only when the song has dialogue and in the dialogue cutscene.
**/
function dialogueUpdate(elapsed:Float)
{
	if (controls.BACK)
	{
		swagDialogue.skip();
		goodBialogue();
	}
	if (controls.ACCEPT)
	{
		if (dialogueEnded)
		{
			if (dialogueList.length > 0) refreshDialogue(true);
			else
			{
				goodBialogue();
			}
		}
		else
		{
			swagDialogue.skip();
		}
	}
}

function goodBialogue()
{
	hasDialogue = false;
	FlxG.sound.music.stop(); // fadeOut(1.5, 0);
	FlxG.sound.play(Paths.sound('panelDisappear'), 0.5);
	FlxTween.tween(bgFade, {alpha: 0}, 0.25,
		{
			ease: FlxEase.circIn
		});
	FlxTween.tween(boxGroup, {y: boxGroup.y + 700}, 0.25,
		{
			ease: FlxEase.circIn,
			onComplete: function() {
				boxGroup.kill();
				charMap.clear();
				bgFade.kill();
			}
		});
		
	startCountdown();
}

function onUpdate(elapsed)
{
	if (hasDialogue) dialogueUpdate(elapsed);
	if (vidPlaying)
	{
		if (IS_HTML5)
		{
			if (ClientPrefs.inDevMode)
			{
				if (controls.UI_RIGHT_P) Html5Video.seek(5);
				if (controls.UI_LEFT_P) Html5Video.seek(-5);
			}
			if ((controls.BACK || controls.ACCEPT) && skippableVideo) Html5Video.skip();
			return;
		}

		if (ClientPrefs.inDevMode)
		{
			if (controls.UI_RIGHT_P) dialogueVideo.time = Math.min(dialogueVideo.time + 5, dialogueVideo.length);
			if (controls.UI_LEFT_P) dialogueVideo.time = Math.min(dialogueVideo.time - 5, 0);
		}
		if (controls.BACK && skippableVideo)
		{
			dialogueVideo.kill();
			dialogueVideo.bitmap.onEndReached.dispatch();
		}
	}
}

function onUpdatePost()
{
	if (swagDialogue != null)
	{
		if (rtlMode && rtlFullText.length > 0)
		{
			var ftLen = swagDialogue.text.length;
			if (ftLen > 0)
			{
				if (ftLen > rtlFullText.length) ftLen = rtlFullText.length;
				var startIndex = rtlFullText.length - ftLen;
				if (startIndex < 0) startIndex = 0;
				rtlDisplayText.text = formatArabicDialogueText(rtlFullText.substring(startIndex));
				Lang.arabicTextFix(rtlDisplayText);
			}
			else rtlDisplayText.text = '';
			rtlDisplayText.updateHitbox();
		}
		else swagDialogue.updateHitbox();
	}
}