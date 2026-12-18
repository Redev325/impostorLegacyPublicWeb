package funkin.states;

import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxColor;
import flixel.effects.FlxFlicker;
import flixel.addons.transition.FlxTransitionableState;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;

class FlashingState extends MusicBeatState
{
	public static var leftState:Bool = false;
	
	var warnText:FlxText;

	/**
	 * Ensure the HTML5 title-screen assets are ready before constructing TitleState.
	 * Non-HTML5 builds complete this immediately through FunkinAssets.
	 */
	function enterTitle():Void
	{
		// The title library is registered with the HTML5 startup preloader.
		// Do not request it a second time here; switch directly using the
		// already-preloaded title assets.
		FlxG.switchState(TitleState.new);
	}
	
	override function create()
	{
		super.create();
		
		warnText = new FlxText(0, 0, FlxG.width, "
WARNING!\n
This mod contains effects that may trigger photosensitivity.\n
Press ESCAPE to disable these effects now.\n
Press ENTER to keep them on.\n
You may change this anytime in the Options menu.
		", 32);
		warnText.setFormat(Paths.DEFAULT_FONT, 32, FlxColor.WHITE, CENTER);
		warnText.screenCenter();
		add(warnText);
	}
	
	override function update(elapsed:Float)
	{
		if (!leftState && (controls.ACCEPT || controls.BACK)) {
			FlxTransitionableState.skipNextTransIn = true;
			FlxTransitionableState.skipNextTransOut = true;
			
			ClientPrefs.photosensitive = controls.BACK;
			FlxG.sound.play(Paths.sound('confirmMenu'));
			
			if (controls.BACK)
			{
				FlxTween.tween(warnText, {alpha: 0}, 1,
				{
					onComplete: function(twn:FlxTween) {
						enterTitle();
					}
				});
			}
			else
			{
				FlxFlicker.flicker(warnText, 1, 0.1, false, true, function(flk:FlxFlicker) {
					new FlxTimer().start(0.5, function(tmr:FlxTimer) {
						enterTitle();
					});
				});
			}
			
			leftState = true;
		}
		
		super.update(elapsed);
	}
}
