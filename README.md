# Personalized evidence-guided alarm triage (PEAT)

Local MATLAB simulations for ventricular tachycardia (VT) alarms. A classifier accepts or rejects the alarm. Two patient-specific detectors measure changes in ECG beats. PEAT assigns a confidence level to the classifier decision without changing it.

[Licensing and credits](#licensing-and-credits) · [Windows binary notices and source](THIRD_PARTY_NOTICES.md#windows-htm-binary)

## Run one record

Clone with `git clone https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT.git`. Start a fresh **64-bit MATLAB R2024b on Windows** in the repository root. Use a writable folder, default MATLAB path and enabled JVM. Install Signal Processing Toolbox and Statistics and Machine Learning Toolbox (the trained SVM). Parallel Computing Toolbox is optional for local process workers. Other platforms and versions are untested.

```matlab
setup_peat
run_tests
r = run_peat(12,61,saveDetails=true);
disp(r(:,["fileName","truth","FA","ML","M","P","level"]))
```

The first run needs internet access to GitHub and PhysioNet. For v160s, expect a false alarm, FA and ML both 1, both detectors 0 and level 3. Allow a few minutes. A faster first check is `run_peat(11,122,sdr=[512 512])`.

### Figures 5–8

Use the detail file from the first example. Each call displays Max and P95 and exports two PNGs to `results/figures/ds12_record61/`. The duration is part of each filename. Repeating the same view replaces those PNGs.

```matlab
short = paper_analysis_plot(r.detail,ecg_duration_sec=20,export_png=true);
long  = paper_analysis_plot(r.detail,ecg_duration_sec=300,export_png=true);
```

The panels show filtered ECG, sample threshold crossings, beat scores and consensus. The dashed line marks 290 s. For a closer look, add `show_sample_scores=true`, `show_raw_ecg=true` or `selected_leads=[1 2]`. This display requires two usable leads. Display selection leaves consensus unchanged.

## Choose the experiment

```matlab
a = run_peat(11,[3 122],classifier="FA",sdr=[512 512]);
b = run_peat(12,32,classifier="ML",sdr=[2048 2048]);
c = run_peat(12,32,classifier="OR",sdr=[1024 1024], ...
    thresholds=[.70 .45],mkn=[3 2 3]);
```

- Every run computes fuzzy algebra (`FA`), logical and machine learning (`ML`) and their logical union (`OR`, the default). `classifier` selects the reported `F0` and `level`. All three levels remain available as `LVL_FA`, `LVL_ML` and `LVL_OR`.
- `sdr=[512 2048]` selects the width for Max first and P95 second. Equal widths reuse one HTM stream per lead. To obtain all six individual CinC2015 detectors, run equal pairs at 512, 1024 and 2048. The paper compares [512 512], [2048 2048] and [512 2048]. Use the default mixed pair for VTaC.
- `thresholds=[.75 .50]` sets inclusive Max and P95 cutoffs. `mkn=[4 2 4]` requires M consecutive high beats per lead, K agreeing leads and N consecutive consensus beats. Change these arguments in a loop to explore a grid on CinC2015. With one recognized lead the original policy uses its sustained run alone. ML reports a negative decision with a note if it lacks two ECG channels.
- After `setup_peat`, inspect `h = htm_config();`, change e.g. `h.sample_stream.encoder.sdr_sparsity = .025;` and pass `htm=h`. Keep sample-stream raw anomaly scores. The `sdr` argument takes precedence. Table 4 parameters are in `ecg_algorithms/htm/core/htm_build_tm_cfg.m`.

### Two implementation details that affect replication

The archived VT simulations use the final **10 seconds** for FA and all leads recognized by `get_ecg_lead_names` for HTM. These are the defaults. The manuscript describes 14 seconds for FA and the first two ECG leads for HTM. To explore that description, call `run_peat(11,3,faWindow=14,firstTwo=true)`. The lead limit applies to the detector only. Both settings retain the same 290–300 s evidence window. Report which settings you used.

## Data and cohorts

`prepare_data` downloads missing files, builds local metadata and returns a table. `run_peat` calls it automatically. Numeric indices are **one-based positions in the original RECORDS file**, before exclusions. Allow several GB for full data and additional space for detailed runs. Use the published dataset citations and terms on the linked pages.

- **12** uses [CinC2015 1.0.0](https://physionet.org/content/challenge-2015/1.0.0/), public training only. Of 341 VT records, v400s and v774s are excluded, leaving 339 (89 true).
- **11** uses [VTaC 1.0](https://physionet.org/content/vtac/1.0/). The 26 excluded indices from Section 2.2.3 are listed in `prepare_data.m`. The 5,011 eligible alarms include the 478 official test alarms (1,440 and 137 true, respectively). The split is joined by record and event. Select `"train"`, `"val"`, `"test"` or `"all"`.

```matlab
cinc = run_peat(12,"all");
vt = run_peat(11,"all");
official = vt(vt.split=="test",:);       % or run_peat(11,"test") alone
peat_score(official.truth,official.OR)
lv1 = official(official.LVL_OR==1,:);
coverage = height(lv1)/height(official)
peat_score(lv1.truth,lv1.OR)
```

Full cohorts can take days. Run small batches of indices for checkpoints. To use local workers, start `parpool("Processes",2)` and pass `parallel=true`. Limit the worker count to fit available RAM. An individual run writes `records.csv` after all selected rows succeed.

```matlab
index = prepare_data(12,"all");
for first = 1:20:height(index)
    ids = index.idx(first:min(first+19,height(index)));
    run_peat(12,ids,sdr=[512 512],download=false);
end
```

### Offline setup and building

For manual data installation, preserve the PhysioNet paths under the following directories. Include LICENSE.txt and keep the original, unfiltered index files. Calling `prepare_data(11,1,download=false)` or its ID 12 equivalent regenerates metadata. Use `download=false` for offline simulations too.

```text
datasets/12/data/training/    RECORDS, ALARMS, <name>.hea, <name>.mat
datasets/11/data/             RECORDS, event_labels.csv, benchmark_data_split.csv
datasets/11/data/waveforms/   <record>/<event>.hea and <record>/<event>.dat
```

`setup_peat` installs the [Windows MEX from v1.0.0](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/tag/v1.0.0) if missing and checks the downloaded SHA-256. For manual installation, verify the hash in `setup_peat.m` and put `htm_ecgad_thin_bridge_mex_v2.mexw64` in `ecg_algorithms/htm/native/mex/`. An existing binary is trusted. The [release](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/tag/v1.0.0) includes the matching source archive and `PEAT-v1.0.0-NOTICES.txt` for redistribution. The Microsoft Visual C++ x64 runtime must be available.

To build from the included C++ sources in a fresh MATLAB session, install Visual Studio 2019 with Desktop development with C++ and a Windows SDK. Run `setup_path; build_htm_mex; setup_peat`. The build selects MATLAB's MSVC 2019 configuration and compiles the bridge and HTM sources together. No separate HTM library or WFDB installation is needed.

## Code and outputs

`setup_path` adds the project code. `run_peat` calls the two dataset adapters, the CinC2015 classifiers and a fresh HTM network per ECG lead and record. The adapters resample to 125 Hz. Classifiers use their original 250 Hz model inputs. HTM uses filtered signals (0.5–40 Hz) and beat boundaries from the first recognized ECG lead. `pipeline/peat_evidence.m` reduces sample scores and evaluates completed beats overlapping the final ten seconds. A run can start earlier. `peat_level` implements Table 3.

Each run has a separate folder under `results/` with settings, record IDs, split, ground truth, decisions, widths, detector flags `M` and `P`, levels and elapsed seconds. `saveDetails=true` adds per-record MAT files with signals, sample and beat scores and decision diagnostics. `peat_score` returns confusion counts, fractions and the 0–100 CinC score with a fivefold false-negative penalty. Undefined ratios are NaN. Filter rows by level, classifier agreement or decision before scoring. For detector-only scores pass `r.M` or `r.P` as the prediction.

## Licensing and credits

The [license guide](LICENSE) explains which terms apply to each part of PEAT. Independently authored project code is available under [MIT](LICENSES/MIT.txt). The adapted CinC2015 classifiers carry GPLv3 terms. The modified HTM implementation and combined Windows MEX carry AGPLv3 terms. Keep the [third-party notices](THIRD_PARTY_NOTICES.md) when redistributing the software.

The [CinC2015 Event 1 entries](https://archive.physionet.org/challenge/2015/sources/) provided the FA implementation by Filip Plešinger, Petr Klimeš, Josef Halámek and Pavel Jurák and the ML entry by Vignesh Kalidas, based on the work of Kalidas and Lakshman S. Tamil. We use [htm.core](https://github.com/htm-community/htm.core) and [cereal](https://github.com/USCiLab/cereal/tree/v1.3.2).

Research code for offline evaluation. The examples generate simulation outputs and plots. Full-cohort results have not been independently recomputed here.
