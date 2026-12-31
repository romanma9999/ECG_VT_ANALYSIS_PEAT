# PEAT third-party notices

These notices cover the software first published in [v1.0.0](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/tag/v1.0.0). The [root license guide](LICENSE) identifies the scope of the original [MIT grant](LICENSES/MIT.txt). The upstream license texts and file-specific notices remain in force.

## CinC2015 classifiers

The [PhysioNet software index](https://archive.physionet.org/challenge/2015/sources/) identifies the Event 1 entries and directs users to each entry’s author and license files. These are modified distributions dated 2026-12-31.

- **FA** — Filip Plešinger, Petr Klimeš, Josef Halámek and Pavel Jurák. The VT subset adapts signal handling, analysis intervals, plotting and diagnostics. [Authors](ecg_algorithms/cinc2015/fuzzy_algebra/AUTHORS.txt) · [Changes](ecg_algorithms/cinc2015/fuzzy_algebra/ATTRIBUTION.txt) · [GNU GPL version 3](ecg_algorithms/cinc2015/fuzzy_algebra/LICENSE.txt).
- **ML** — Vignesh Kalidas submitted the entry. The associated publication is by Kalidas and Lakshman S. Tamil. The VT subset adds input checks, model lookup and diagnostic output. [Authors](ecg_algorithms/cinc2015/logic_ml/AUTHORS.txt) · [Changes](ecg_algorithms/cinc2015/logic_ml/ATTRIBUTION.txt) · [GNU GPL version 3](ecg_algorithms/cinc2015/logic_ml/LICENSE.txt).

The ML entry supplies the trained `vtchPredictive_Model.mat` file. Its SHA-256 is `41e4b5b70800df64ea39d0a670ebe3820ada98f6471e9f5e47a7a85573d3f11c`. The file is unchanged. It is included with the entry’s GPLv3 notice. No separate model license or training pipeline was identified in the archived entry. Do not infer permission to reuse training records from the presence of the model.

## Windows HTM binary

The [build script](ecg_algorithms/htm/native/build_htm_mex.m) compiles the [MATLAB bridge](ecg_algorithms/htm/native/src/htm_ecgad_runner_mex.cpp) together with a modified subset of [htm.core](https://github.com/htm-community/htm.core) v2.1.196. The combined binary is distributed under [GNU AGPL version 3](external/htm.core/LICENSE.txt), without warranty to the extent permitted by law. Copyright holders include Numenta, Inc. and David McDougall. The [modification notice](external/htm.core/NOTICE.txt) covers the connection-gap parameter, logging and diagnostic paths.

- **Binary** — [htm_ecgad_thin_bridge_mex_v2.mexw64](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/download/v1.0.0/htm_ecgad_thin_bridge_mex_v2.mexw64), SHA-256 `e4c7f7af7d09c4aa7bca5e932cd104da2099e7ba92f92d7213f68e3cbbefcfcd`.
- **Corresponding project source** — [download the v1.0.0 ZIP](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/archive/refs/tags/v1.0.0.zip) or [browse commit 9750f65](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/tree/9750f65875d592c68006e956e51e63bf9f61aab0). The archive contains the bridge, HTM sources, dependency headers and [build instructions](README.md#offline-setup-and-building). Run `setup_path; build_htm_mex; setup_peat` in the repository root with MATLAB R2024b and MSVC 2019 on Windows x64.
- **Binary notices** — [download PEAT-v1.0.0-NOTICES.txt](https://github.com/romanma9999/ECG_VT_ANALYSIS_PEAT/releases/download/v1.0.0/PEAT-v1.0.0-NOTICES.txt) alongside the binary. Keep these notices with redistributed copies.

## Included C++ headers

The [cereal 1.3.2 headers](external/htm.core/include/cereal) by Randolph Voorhies, Shane Grant and contributors carry the [BSD 3-Clause license](external/htm.core/include/cereal/LICENSE). Individual notices include Juan Pedro Bolívar Puente. The following components have additional terms.

- René Nyffenegger’s base64 helper carries a [zlib-style license](external/htm.core/include/cereal/external/LICENSE).
- RapidJSON carries an [MIT notice](external/htm.core/include/cereal/external/rapidjson/LICENSE) and the [MIT permission text](https://opensource.org/license/mit). Its bundled Microsoft integer-type compatibility headers have [separate BSD terms](external/htm.core/include/cereal/external/rapidjson/msinttypes/LICENSE).
- RapidXML by Marcin Kalicinski offers a [choice of Boost Software License 1.0 or MIT](external/htm.core/include/cereal/external/rapidxml/license.txt).
- The [polymorphic implementation](external/htm.core/include/cereal/details/polymorphic_impl.hpp) and [static object helpers](external/htm.core/include/cereal/details/static_object.hpp) credit Robert Ramey and David Abrahams for Boost material under the [Boost Software License 1.0](https://www.boost.org/LICENSE_1_0.txt).

## Distribution and external dependencies

Preserve copyright, authorship, license and warranty notices. Mark changes to GPLv3 and AGPLv3 works prominently with a relevant date. When distributing covered binaries by download, give recipients equivalent access to the complete corresponding source for the exact version, including build scripts, under section 6. If you change the binary, the original archive alone will no longer describe your build. For modified AGPL software supporting remote network interaction, see section 13 on offering source to remote users. Section 13 of each license also describes how the GPLv3 and AGPLv3 portions of a combination retain their respective terms.

**MATLAB** and its toolboxes are separately licensed. The MEX uses the MATLAB API and dynamically loads `libmx.dll` and `libmex.dll`. Users supply MATLAB, its libraries and the required toolboxes. The repository does not distribute MathWorks headers, libraries or a MATLAB runtime. See the [MathWorks agreement for your installation](https://www.mathworks.com/matlabcentral/answers/1979884-where-can-i-find-the-mathworks-software-license-agreement), including the deployment terms for user files and API code. No exception for proprietary linking is granted here. Anyone redistributing the linked binary should confirm that their distribution satisfies both the applicable MathWorks terms and the AGPLv3 source requirements, including the treatment of external libraries.

**Data** are downloaded from PhysioNet and kept outside Git. [CinC2015 1.0.0](https://physionet.org/content/challenge-2015/1.0.0/) supplies [GPLv3 terms](https://physionet.org/files/challenge-2015/1.0.0/LICENSE.txt). [VTaC 1.0](https://physionet.org/content/vtac/1.0/) supplies [Creative Commons Attribution-ShareAlike 4.0 terms](https://physionet.org/files/vtac/1.0/LICENSE.txt). Keep each dataset’s license and follow the citations on its landing page. Before sharing data or waveform extracts, check those terms, including attribution and share-alike requirements where applicable. No right to the underlying data is granted by PEAT’s MIT license.
