use super::*;

#[derive(Clone, Debug, Default)]
pub(super) struct ZipExtractState {
    stage: String, // "idle", "extract", "done", "error"
    done: usize,
    total: usize,
    bytes_done: u64,
    cur_file: String,
    error: String,
}

impl ZipExtractState {
    pub(super) fn idle() -> Self {
        Self {
            stage: "idle".to_string(),
            ..Default::default()
        }
    }
}
impl AoeGameBridge {
    pub(super) fn start_zip_extract_impl(
        &mut self,
        zip_path: GString,
        dest_orig: GString,
        dest_hd: GString,
    ) -> bool {
        let zip_p = std::path::PathBuf::from(zip_path.to_string());
        let orig_dir = std::path::PathBuf::from(dest_orig.to_string());
        let hd_dir = std::path::PathBuf::from(dest_hd.to_string());
        if !zip_p.exists() {
            if let Ok(mut st) = self.zip_state.lock() {
                st.stage = "error".to_string();
                st.error = format!("ZIP-Datei nicht gefunden: {}", zip_p.display());
            }
            return false;
        }
        self.zip_cancel
            .store(false, std::sync::atomic::Ordering::SeqCst);
        if let Ok(mut st) = self.zip_state.lock() {
            *st = ZipExtractState {
                stage: "extract".to_string(),
                done: 0,
                total: 0,
                bytes_done: 0,
                cur_file: zip_p
                    .file_name()
                    .map(|n| n.to_string_lossy().into_owned())
                    .unwrap_or_default(),
                error: String::new(),
            };
        }

        let state = std::sync::Arc::clone(&self.zip_state);
        let cancel = std::sync::Arc::clone(&self.zip_cancel);
        std::thread::spawn(move || {
            let run = || -> Result<usize, String> {
                use std::collections::HashSet;
                use std::io::{BufReader, BufWriter, Read, Write};

                let f = std::fs::File::open(&zip_p)
                    .map_err(|e| format!("ZIP konnte nicht geöffnet werden: {e}"))?;
                let reader = BufReader::with_capacity(256 * 1024, f);
                let mut archive = zip::ZipArchive::new(reader)
                    .map_err(|e| format!("Ungültiges ZIP-Archiv: {e}"))?;

                let total_entries = archive.len();
                let mut file_indices = Vec::with_capacity(total_entries);
                for i in 0..total_entries {
                    if let Ok(entry) = archive.by_index_raw(i) {
                        let name = entry.name();
                        if !name.ends_with('/') && !name.contains("..") {
                            file_indices.push(i);
                        }
                    }
                }
                let total = file_indices.len();
                if total == 0 {
                    return Err("Keine Dateien im ZIP-Archiv gefunden.".to_string());
                }
                if let Ok(mut st) = state.lock() {
                    st.total = total;
                }

                std::fs::create_dir_all(&orig_dir)
                    .map_err(|e| format!("Zielordner konnte nicht erstellt werden: {e}"))?;
                let mut created_dirs: HashSet<std::path::PathBuf> = HashSet::new();
                created_dirs.insert(orig_dir.clone());

                let mut buf = vec![0u8; 64 * 1024];
                let mut extracted = 0usize;
                let mut bytes_done = 0u64;

                for (pos, idx) in file_indices.into_iter().enumerate() {
                    if cancel.load(std::sync::atomic::Ordering::SeqCst) {
                        return Err("Import abgebrochen.".to_string());
                    }
                    let mut entry = archive
                        .by_index(idx)
                        .map_err(|e| format!("Fehler beim Lesen von Eintrag #{idx}: {e}"))?;
                    let norm = entry.name().replace('\\', "/");
                    let out_path = if let Some(rest) = norm.strip_prefix("original_assets_hd/") {
                        hd_dir.join(rest)
                    } else {
                        let rel = norm.strip_prefix("original_assets/").unwrap_or(&norm);
                        orig_dir.join(rel)
                    };
                    if let Some(parent) = out_path.parent()
                        && !created_dirs.contains(parent)
                    {
                        std::fs::create_dir_all(parent)
                            .map_err(|e| format!("Ordnerfehler {}: {e}", parent.display()))?;
                        created_dirs.insert(parent.to_path_buf());
                    }
                    let out_f = std::fs::File::create(&out_path)
                        .map_err(|e| format!("Schreibfehler {}: {e}", out_path.display()))?;
                    let mut writer = BufWriter::with_capacity(64 * 1024, out_f);
                    loop {
                        let n = entry
                            .read(&mut buf)
                            .map_err(|e| format!("Entpackfehler {norm}: {e}"))?;
                        if n == 0 {
                            break;
                        }
                        writer
                            .write_all(&buf[..n])
                            .map_err(|e| format!("Schreibfehler {norm}: {e}"))?;
                        bytes_done += n as u64;
                    }
                    writer
                        .flush()
                        .map_err(|e| format!("Flush-Fehler {norm}: {e}"))?;
                    extracted += 1;

                    if ((pos & 3) == 0 || pos + 1 == total)
                        && let Ok(mut st) = state.lock()
                    {
                        st.done = extracted;
                        st.bytes_done = bytes_done;
                        st.cur_file = norm
                            .strip_prefix("original_assets/")
                            .unwrap_or(&norm)
                            .to_string();
                    }
                }
                Ok(extracted)
            };

            match run() {
                Ok(extracted) => {
                    if let Ok(mut st) = state.lock() {
                        st.done = extracted;
                        st.stage = "done".to_string();
                    }
                }
                Err(msg) => {
                    if let Ok(mut st) = state.lock() {
                        st.stage = "error".to_string();
                        st.error = msg;
                    }
                }
            }
        });
        true
    }

    pub(super) fn get_zip_extract_status_json_impl(&self) -> GString {
        let st = self.zip_state.lock().map(|g| g.clone()).unwrap_or_default();
        GString::from(
            &serde_json::json!({
                "stage": st.stage,
                "done": st.done,
                "total": st.total,
                "bytes_done": st.bytes_done,
                "cur_file": st.cur_file,
                "error": st.error,
            })
            .to_string(),
        )
    }

    pub(super) fn cancel_zip_extract_impl(&mut self) {
        self.zip_cancel
            .store(true, std::sync::atomic::Ordering::SeqCst);
    }
}
