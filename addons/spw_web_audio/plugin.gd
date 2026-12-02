@tool
extends EditorPlugin

class SongExporter extends EditorExportPlugin:
    func _get_name() -> String:
        return "SPWWebAudio"

    func _export_begin(features: PackedStringArray, _debug: bool, path: String, _flags: int) -> void:
        if not features.has("web_song_packs"):
            return
        var output := ProjectSettings.globalize_path(path).get_base_dir().path_join("songs")
        if DirAccess.make_dir_recursive_absolute(output) != OK:
            push_error("Cannot create soundtrack directory: " + output)
            return
        var root := "res://audio/drum/songs"
        for id in DirAccess.get_directories_at(root):
            var dest := output.path_join(id + ".zip")
            var err := _write_song(root.path_join(id), dest)
            if err != OK:
                push_error("Cannot export soundtrack %s: %s" % [id, error_string(err)])
                return

    func _write_song(source: String, dest: String) -> Error:
        var zip := ZIPPacker.new()
        var err := zip.open(dest)
        if err != OK:
            return err
        for file in ["backing.ogg", "don.wav", "ka.wav", "don_1.wav", "ka_1.wav", "don_2.wav", "ka_2.wav"]:
            var bytes := FileAccess.get_file_as_bytes(source.path_join(file))
            if bytes.is_empty():
                err = ERR_FILE_CORRUPT
                break
            err = zip.start_file(file)
            if err != OK:
                break
            err = zip.write_file(bytes)
            if err != OK:
                break
            err = zip.close_file()
            if err != OK:
                break
        var close_err := zip.close()
        if err == OK:
            err = close_err
        if err != OK:
            DirAccess.remove_absolute(dest)
        return err

var _exporter := SongExporter.new()

func _enter_tree() -> void:
    add_export_plugin(_exporter)

func _exit_tree() -> void:
    remove_export_plugin(_exporter)
