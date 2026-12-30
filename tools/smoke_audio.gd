# Run headless and check the process log for resource leaks after the success marker.
extends SceneTree

const Manager := preload("res://scripts/audio_manager.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for paused in [false, true]:
		var audio := Manager.new()
		root.add_child(audio)
		# A silent sample keeps the test independent of the installed asset packs.
		var sample := AudioStreamWAV.new()
		var pcm := PackedByteArray()
		pcm.resize(44100)
		sample.data = pcm
		if audio._music_player.stream == null:
			audio._music_player.stream = sample
			audio._music_player.play()
		for player in [audio._ambient_player, audio._sfx_players[0]]:
			player.stream = sample
			player.play()
		await process_frame
		if not audio._music_player.playing:
			push_error("Music playback did not start")
			quit(1)
			return
		audio.pause_music_temporarily(paused)
		root.remove_child(audio)
		for player in [audio._music_player, audio._ambient_player] + audio._sfx_players:
			if player.stream != null or player.playing:
				push_error("Audio player retained a stream after scene exit")
				audio.free()
				quit(1)
				return
		audio.free()
	print("AUDIO TEST OK")
	quit()
