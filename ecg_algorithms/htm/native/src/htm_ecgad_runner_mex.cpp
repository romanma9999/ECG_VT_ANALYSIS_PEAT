#include "mex.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

#include <htm/algorithms/TemporalMemory.hpp>
#include <htm/encoders/ScalarEncoder.hpp>
#include <htm/types/Sdr.hpp>

namespace {

using htm::ScalarEncoder;
using htm::ScalarEncoderParameters;
using htm::SDR;
using htm::TemporalMemory;

struct EncoderHolder {
  std::unique_ptr<ScalarEncoder> encoder;
  size_t width = 0;
};

struct TMHolder {
  std::unique_ptr<TemporalMemory> tm;
  size_t column_count = 0;
};

std::unordered_map<uint64_t, EncoderHolder> &encoderRegistry() {
  static std::unordered_map<uint64_t, EncoderHolder> registry;
  return registry;
}

std::unordered_map<uint64_t, TMHolder> &tmRegistry() {
  static std::unordered_map<uint64_t, TMHolder> registry;
  return registry;
}

uint64_t &nextHandle() {
  static uint64_t handle = 1;
  return handle;
}

void cleanupRegistries();

void ensureAtExitRegistered() {
  static bool registered = false;
  if (!registered) {
    mexAtExit(cleanupRegistries);
    registered = true;
  }
}

void cleanupRegistries() {
  encoderRegistry().clear();
  tmRegistry().clear();
}

bool hasField(const mxArray *s, const char *name) {
  return mxIsStruct(s) && mxGetField(s, 0, name) != nullptr;
}

double asScalar(const mxArray *x, const char *name) {
  if (!x || mxIsEmpty(x) || !mxIsNumeric(x) || mxIsComplex(x) ||
      mxGetNumberOfElements(x) != 1) {
    throw std::runtime_error(std::string(name) + " must be a scalar numeric value.");
  }
  return mxGetScalar(x);
}

bool asBool(const mxArray *x, const char *name) {
  if (!x || mxIsEmpty(x)) {
    throw std::runtime_error(std::string(name) + " must be a logical scalar.");
  }
  if (mxIsLogicalScalar(x)) {
    return mxIsLogicalScalarTrue(x);
  }
  if (mxIsNumeric(x) && !mxIsComplex(x) && mxGetNumberOfElements(x) == 1) {
    return mxGetScalar(x) != 0.0;
  }
  throw std::runtime_error(std::string(name) + " must be a logical scalar.");
}

std::string asString(const mxArray *x, const char *name) {
  if (!x || mxIsEmpty(x) || !mxIsChar(x)) {
    throw std::runtime_error(std::string(name) + " must be a non-empty string.");
  }
  char *buf = mxArrayToString(x);
  if (!buf) {
    throw std::runtime_error(std::string(name) + " string conversion failed.");
  }
  std::string out(buf);
  mxFree(buf);
  return out;
}

uint64_t asHandle(const mxArray *x, const char *name) {
  if (!x || mxIsEmpty(x) || mxGetNumberOfElements(x) != 1) {
    throw std::runtime_error(std::string(name) + " must be a scalar handle.");
  }
  if (mxGetClassID(x) == mxUINT64_CLASS) {
    return *(reinterpret_cast<const uint64_t *>(mxGetData(x)));
  }
  if (mxIsNumeric(x) && !mxIsComplex(x)) {
    const double v = mxGetScalar(x);
    if (!(v >= 1.0)) {
      throw std::runtime_error(std::string(name) + " must be a positive handle.");
    }
    return static_cast<uint64_t>(v);
  }
  throw std::runtime_error(std::string(name) + " must be a scalar handle.");
}

mxArray *makeHandle(uint64_t handle) {
  mxArray *out = mxCreateNumericMatrix(1, 1, mxUINT64_CLASS, mxREAL);
  *(reinterpret_cast<uint64_t *>(mxGetData(out))) = handle;
  return out;
}

mxArray *makeIndexVector(const std::vector<htm::UInt> &indices) {
  mxArray *out = mxCreateDoubleMatrix(static_cast<mwSize>(indices.size()), 1, mxREAL);
  double *p = mxGetPr(out);
  for (size_t i = 0; i < indices.size(); ++i) {
    p[i] = static_cast<double>(indices[i]) + 1.0;
  }
  return out;
}

std::vector<htm::UInt> asSparseIndexVector(const mxArray *x, size_t width,
                                           const char *name) {
  if (!x || mxIsEmpty(x)) {
    return {};
  }
  if (!mxIsNumeric(x) || mxIsComplex(x)) {
    throw std::runtime_error(std::string(name) + " must be a numeric vector.");
  }
  const size_t n = mxGetNumberOfElements(x);
  std::vector<htm::UInt> out;
  out.reserve(n);
  const double *p = mxGetPr(x);
  for (size_t i = 0; i < n; ++i) {
    const double val = p[i];
    const double idx0 = val - 1.0;
    if (!(std::floor(idx0) == idx0 && idx0 >= 0.0 &&
          idx0 < static_cast<double>(width))) {
      throw std::runtime_error(std::string(name) +
                               " contains an out-of-range sparse index.");
    }
    out.push_back(static_cast<htm::UInt>(idx0));
  }
  return out;
}

void fillSparseIndexVector(const mxArray *x, size_t width, const char *name,
                           std::vector<htm::UInt> &out) {
  out.clear();
  if (!x || mxIsEmpty(x)) {
    return;
  }
  if (!mxIsNumeric(x) || mxIsComplex(x)) {
    throw std::runtime_error(std::string(name) + " must be a numeric vector.");
  }

  const size_t n = mxGetNumberOfElements(x);
  if (n > out.capacity()) {
    out.reserve(n);
  }

  const double *p = mxGetPr(x);
  for (size_t i = 0; i < n; ++i) {
    const double idx0 = p[i] - 1.0;
    if (!(std::floor(idx0) == idx0 && idx0 >= 0.0 &&
          idx0 < static_cast<double>(width))) {
      throw std::runtime_error(std::string(name) +
                               " contains an out-of-range sparse index.");
    }
    out.push_back(static_cast<htm::UInt>(idx0));
  }
}

std::pair<const double *, size_t> asNumericVectorView(const mxArray *x, const char *name) {
  if (!x || mxIsEmpty(x) || !mxIsNumeric(x) || mxIsComplex(x)) {
    throw std::runtime_error(std::string(name) + " must be a numeric vector.");
  }
  return {mxGetPr(x), static_cast<size_t>(mxGetNumberOfElements(x))};
}

struct BoolBatchArg {
  bool is_scalar = false;
  bool scalar_value = false;
  std::vector<uint8_t> values;

  bool at(size_t idx) const {
    return is_scalar ? scalar_value : (values[idx] != 0u);
  }
};

BoolBatchArg asBoolBatchArg(const mxArray *x, size_t expected_len,
                            const char *name) {
  if (!x || mxIsEmpty(x)) {
    throw std::runtime_error(std::string(name) + " must be a logical or numeric vector.");
  }

  const size_t n = mxGetNumberOfElements(x);
  if (!(n == 1 || n == expected_len)) {
    throw std::runtime_error(std::string(name) +
                             " must be a scalar or match the batch length.");
  }

  BoolBatchArg out;
  out.is_scalar = (n == 1);
  if (!out.is_scalar) {
    out.values.assign(expected_len, 0u);
  }

  if (mxIsLogical(x)) {
    const mxLogical *p = mxGetLogicals(x);
    if (n == 1) {
      out.scalar_value = (p[0] != 0);
    } else {
      for (size_t i = 0; i < expected_len; ++i) {
        out.values[i] = static_cast<uint8_t>(p[i] != 0);
      }
    }
    return out;
  }

  if (!mxIsNumeric(x) || mxIsComplex(x)) {
    throw std::runtime_error(std::string(name) + " must be a logical or numeric vector.");
  }

  const double *p = mxGetPr(x);
  if (n == 1) {
    out.scalar_value = (p[0] != 0.0);
  } else {
    for (size_t i = 0; i < expected_len; ++i) {
      out.values[i] = static_cast<uint8_t>(p[i] != 0.0);
    }
  }
  return out;
}

size_t matrixColumnCount(const mxArray *x, size_t width, const char *name) {
  if (!x || mxIsEmpty(x) || mxIsComplex(x) || !(mxIsNumeric(x) || mxIsLogical(x))) {
    throw std::runtime_error(std::string(name) + " must be a numeric or logical matrix.");
  }
  const mwSize rows = mxGetM(x);
  const mwSize cols = mxGetN(x);
  if (rows != static_cast<mwSize>(width)) {
    throw std::runtime_error(std::string(name) + " row count must match TM column count.");
  }
  return static_cast<size_t>(cols);
}

SDR sparseToSdr(const std::vector<htm::UInt> &indices, size_t width) {
  SDR sdr({static_cast<htm::UInt>(width)});
  sdr.setSparse(indices);
  return sdr;
}

EncoderHolder &lookupEncoder(uint64_t handle) {
  auto &registry = encoderRegistry();
  auto it = registry.find(handle);
  if (it == registry.end()) {
    throw std::runtime_error("Unknown encoder handle.");
  }
  return it->second;
}

TMHolder &lookupTM(uint64_t handle) {
  auto &registry = tmRegistry();
  auto it = registry.find(handle);
  if (it == registry.end()) {
    throw std::runtime_error("Unknown temporal memory handle.");
  }
  return it->second;
}

mxArray *commandBridgeInfo() {
  const char *fields[] = {"api", "commands"};
  mxArray *out = mxCreateStructMatrix(1, 1, 2, fields);
  mxSetField(out, 0, "api", mxCreateString("thin_stateful_bridge"));

  const char *commands[] = {
      "cleanup",          "bridge_info",          "encoder_create",
      "encoder_encode",   "encoder_encode_many", "encoder_encode_many_indices",
      "encoder_destroy",  "tm_create",
      "tm_compute",       "tm_compute_batch", "tm_compute_batch_indices",
      "tm_get_predicted_columns", "tm_get_active_cells",
      "tm_make_permanent", "tm_reset",            "tm_destroy"};
  mxArray *cmds = mxCreateCellMatrix(1, 16);
  for (mwIndex i = 0; i < 16; ++i) {
    mxSetCell(cmds, i, mxCreateString(commands[i]));
  }
  mxSetField(out, 0, "commands", cmds);
  return out;
}

mxArray *commandEncoderCreate(const mxArray *cfg) {
  if (!mxIsStruct(cfg) || mxGetNumberOfElements(cfg) != 1) {
    throw std::runtime_error("encoder_create requires a scalar config struct.");
  }

  ScalarEncoderParameters params;
  params.minimum = asScalar(mxGetField(cfg, 0, "minimum"), "minimum");
  params.maximum = asScalar(mxGetField(cfg, 0, "maximum"), "maximum");
  if (!(params.maximum > params.minimum)) {
    throw std::runtime_error("Encoder maximum must exceed minimum.");
  }

  if (hasField(cfg, "clip_input")) {
    params.clipInput = asBool(mxGetField(cfg, 0, "clip_input"), "clip_input");
  }
  if (hasField(cfg, "periodic")) {
    params.periodic = asBool(mxGetField(cfg, 0, "periodic"), "periodic");
  }
  if (hasField(cfg, "category")) {
    params.category = asBool(mxGetField(cfg, 0, "category"), "category");
  }
  if (hasField(cfg, "size")) {
    params.size = static_cast<htm::UInt>(asScalar(mxGetField(cfg, 0, "size"), "size"));
  }
  if (hasField(cfg, "sparsity")) {
    params.sparsity = static_cast<htm::Real>(asScalar(mxGetField(cfg, 0, "sparsity"), "sparsity"));
  }
  if (hasField(cfg, "active_bits")) {
    params.activeBits =
        static_cast<htm::UInt>(asScalar(mxGetField(cfg, 0, "active_bits"), "active_bits"));
  }

  auto holder = EncoderHolder();
  holder.encoder = std::make_unique<ScalarEncoder>(params);
  holder.width = static_cast<size_t>(holder.encoder->size);

  const uint64_t handle = nextHandle()++;
  encoderRegistry().emplace(handle, std::move(holder));

  const char *fields[] = {"handle", "width"};
  mxArray *out = mxCreateStructMatrix(1, 1, 2, fields);
  mxSetField(out, 0, "handle", makeHandle(handle));
  mxSetField(out, 0, "width", mxCreateDoubleScalar(static_cast<double>(lookupEncoder(handle).width)));
  return out;
}

mxArray *commandEncoderEncode(const mxArray *handle_arg, const mxArray *value_arg) {
  auto &holder = lookupEncoder(asHandle(handle_arg, "encoder_handle"));
  const double value = asScalar(value_arg, "value");
  SDR encoding({static_cast<htm::UInt>(holder.width)});
  holder.encoder->encode(value, encoding);
  return makeIndexVector(encoding.getSparse());
}

mxArray *commandEncoderEncodeMany(const mxArray *handle_arg, const mxArray *values_arg) {
  auto &holder = lookupEncoder(asHandle(handle_arg, "encoder_handle"));
  const auto values_view = asNumericVectorView(values_arg, "values");
  const double *values = values_view.first;
  const size_t n_values = values_view.second;
  std::vector<mwIndex> ir;
  std::vector<mwIndex> jc(n_values + 1, 0);
  ir.reserve(std::min<size_t>(holder.width * n_values, static_cast<size_t>(1 << 20)));
  SDR encoding({static_cast<htm::UInt>(holder.width)});

  for (size_t i = 0; i < n_values; ++i) {
    holder.encoder->encode(values[i], encoding);
    const auto sparse = encoding.getSparse();

    if (ir.size() + sparse.size() > ir.capacity()) {
      const size_t target_cap = std::max(ir.capacity() * 2, ir.size() + sparse.size());
      ir.reserve(target_cap);
    }

    for (const auto idx : sparse) {
      ir.push_back(static_cast<mwIndex>(idx));
    }
    jc[i + 1] = static_cast<mwIndex>(ir.size());
  }

  mxArray *out = mxCreateSparse(static_cast<mwSize>(holder.width),
                                static_cast<mwSize>(n_values),
                                static_cast<mwSize>(ir.size()), mxREAL);
  mwIndex *out_jc = mxGetJc(out);
  mwIndex *out_ir = mxGetIr(out);
  double *out_pr = mxGetPr(out);

  std::memcpy(out_jc, jc.data(), jc.size() * sizeof(mwIndex));
  if (!ir.empty()) {
    std::memcpy(out_ir, ir.data(), ir.size() * sizeof(mwIndex));
    std::fill_n(out_pr, ir.size(), 1.0);
  }
  return out;
}

mxArray *commandEncoderEncodeManyIndices(const mxArray *handle_arg, const mxArray *values_arg) {
  auto &holder = lookupEncoder(asHandle(handle_arg, "encoder_handle"));
  const auto values_view = asNumericVectorView(values_arg, "values");
  const double *values = values_view.first;
  const size_t n_values = values_view.second;

  mxArray *out = mxCreateCellMatrix(1, static_cast<mwSize>(n_values));
  SDR encoding({static_cast<htm::UInt>(holder.width)});

  for (size_t i = 0; i < n_values; ++i) {
    holder.encoder->encode(values[i], encoding);
    mxSetCell(out, static_cast<mwIndex>(i), makeIndexVector(encoding.getSparse()));
  }

  return out;
}

void commandEncoderDestroy(const mxArray *handle_arg) {
  encoderRegistry().erase(asHandle(handle_arg, "encoder_handle"));
}

mxArray *commandTMCreate(const mxArray *cfg) {
  if (!mxIsStruct(cfg) || mxGetNumberOfElements(cfg) != 1) {
    throw std::runtime_error("tm_create requires a scalar config struct.");
  }

  const auto column_count =
      static_cast<size_t>(asScalar(mxGetField(cfg, 0, "column_count"), "column_count"));
  const auto cells_per_column = static_cast<htm::CellIdx>(
      asScalar(mxGetField(cfg, 0, "cells_per_column"), "cells_per_column"));
  const auto activation_threshold = static_cast<htm::SynapseIdx>(
      asScalar(mxGetField(cfg, 0, "activation_threshold"), "activation_threshold"));
  const auto initial_permanence = static_cast<htm::Permanence>(
      asScalar(mxGetField(cfg, 0, "initial_permanence"), "initial_permanence"));
  const auto connected_permanence = static_cast<htm::Permanence>(
      asScalar(mxGetField(cfg, 0, "connected_permanence"), "connected_permanence"));
  const auto min_threshold = static_cast<htm::SynapseIdx>(
      asScalar(mxGetField(cfg, 0, "min_threshold"), "min_threshold"));
  const auto max_new_synapse_count = static_cast<htm::SynapseIdx>(
      asScalar(mxGetField(cfg, 0, "max_new_synapse_count"), "max_new_synapse_count"));
  const auto permanence_increment = static_cast<htm::Permanence>(
      asScalar(mxGetField(cfg, 0, "permanence_increment"), "permanence_increment"));
  const auto permanence_decrement = static_cast<htm::Permanence>(
      asScalar(mxGetField(cfg, 0, "permanence_decrement"), "permanence_decrement"));
  const auto predicted_segment_decrement = static_cast<htm::Permanence>(
      asScalar(mxGetField(cfg, 0, "predicted_segment_decrement"), "predicted_segment_decrement"));
  const auto cell_gap = static_cast<htm::UInt>(
      asScalar(mxGetField(cfg, 0, "cell_new_connection_max_segments_gap"),
               "cell_new_connection_max_segments_gap"));
  const auto seed = static_cast<htm::Int>(asScalar(mxGetField(cfg, 0, "seed"), "seed"));
  const auto max_segments_per_cell = static_cast<htm::SegmentIdx>(
      asScalar(mxGetField(cfg, 0, "max_segments_per_cell"), "max_segments_per_cell"));
  const auto max_synapses_per_segment = static_cast<htm::SynapseIdx>(
      asScalar(mxGetField(cfg, 0, "max_synapses_per_segment"), "max_synapses_per_segment"));

  auto holder = TMHolder();
  holder.column_count = column_count;
  holder.tm = std::make_unique<TemporalMemory>(
      std::vector<htm::CellIdx>{static_cast<htm::CellIdx>(column_count)},
      cells_per_column, activation_threshold, initial_permanence,
      connected_permanence, min_threshold, max_new_synapse_count,
      permanence_increment, permanence_decrement, predicted_segment_decrement,
      cell_gap, seed, max_segments_per_cell, max_synapses_per_segment);

  const uint64_t handle = nextHandle()++;
  tmRegistry().emplace(handle, std::move(holder));

  const char *fields[] = {"handle", "column_count"};
  mxArray *out = mxCreateStructMatrix(1, 1, 2, fields);
  mxSetField(out, 0, "handle", makeHandle(handle));
  mxSetField(out, 0, "column_count", mxCreateDoubleScalar(static_cast<double>(column_count)));
  return out;
}

mxArray *commandTMCompute(const mxArray *handle_arg, const mxArray *indices_arg,
                          const mxArray *learn_arg, const mxArray *permanent_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  const auto sparse = asSparseIndexVector(indices_arg, holder.column_count, "active_columns");
  const bool learn = asBool(learn_arg, "learn");
  const bool permanent = asBool(permanent_arg, "permanent");
  const SDR active = sparseToSdr(sparse, holder.column_count);
  holder.tm->compute(active, learn, permanent);
  return mxCreateDoubleScalar(static_cast<double>(holder.tm->anomaly));
}

mxArray *commandTMComputeBatchSparse(TMHolder &holder, const mxArray *active_arg,
                                     const BoolBatchArg &learn_cfg,
                                     const BoolBatchArg &permanent_cfg) {
  const mwIndex *jc = mxGetJc(active_arg);
  const mwIndex *ir = mxGetIr(active_arg);
  const size_t batch_len = static_cast<size_t>(mxGetN(active_arg));

  mxArray *out = mxCreateDoubleMatrix(static_cast<mwSize>(batch_len), 1, mxREAL);
  double *p = mxGetPr(out);

  std::vector<htm::UInt> sparse;
  sparse.reserve(std::min<size_t>(holder.column_count, 64));
  SDR active({static_cast<htm::UInt>(holder.column_count)});
  const bool scalar_flags = learn_cfg.is_scalar && permanent_cfg.is_scalar;

  for (size_t col = 0; col < batch_len; ++col) {
    const mwIndex start = jc[col];
    const mwIndex end = jc[col + 1];
    sparse.clear();
    if (static_cast<size_t>(end - start) > sparse.capacity()) {
      sparse.reserve(static_cast<size_t>(end - start));
    }
    for (mwIndex i = start; i < end; ++i) {
      if (ir[i] >= static_cast<mwIndex>(holder.column_count)) {
        throw std::runtime_error("active_columns contains an out-of-range sparse index.");
      }
      sparse.push_back(static_cast<htm::UInt>(ir[i]));
    }
    active.setSparse(sparse);
    if (scalar_flags) {
      holder.tm->compute(active, learn_cfg.scalar_value, permanent_cfg.scalar_value);
    } else {
      holder.tm->compute(active, learn_cfg.at(col), permanent_cfg.at(col));
    }
    p[col] = static_cast<double>(holder.tm->anomaly);
  }

  return out;
}

mxArray *commandTMComputeBatch(const mxArray *handle_arg, const mxArray *active_arg,
                               const mxArray *learn_arg, const mxArray *permanent_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  const size_t batch_len = matrixColumnCount(active_arg, holder.column_count, "active_columns");
  const auto learn_cfg = asBoolBatchArg(learn_arg, batch_len, "learn");
  const auto permanent_cfg = asBoolBatchArg(permanent_arg, batch_len, "permanent");
  const bool is_sparse = mxIsSparse(active_arg);
  const bool is_logical = mxIsLogical(active_arg);

  if (is_sparse) {
    return commandTMComputeBatchSparse(holder, active_arg, learn_cfg, permanent_cfg);
  }

  const size_t rows = static_cast<size_t>(mxGetM(active_arg));

  const mxLogical *logical_data = nullptr;
  const double *numeric_data = nullptr;

  if (is_logical) {
    logical_data = mxGetLogicals(active_arg);
  } else {
    numeric_data = mxGetPr(active_arg);
  }

  mxArray *out = mxCreateDoubleMatrix(static_cast<mwSize>(batch_len), 1, mxREAL);
  double *p = mxGetPr(out);
  std::vector<htm::UInt> sparse;
  sparse.reserve(std::min<size_t>(holder.column_count, 64));
  SDR active({static_cast<htm::UInt>(holder.column_count)});
  const bool scalar_flags = learn_cfg.is_scalar && permanent_cfg.is_scalar;

  for (size_t col = 0; col < batch_len; ++col) {
    sparse.clear();

    if (is_logical) {
      const mxLogical *col_ptr = logical_data + (col * rows);
      for (size_t row = 0; row < rows; ++row) {
        if (col_ptr[row] != 0) {
          sparse.push_back(static_cast<htm::UInt>(row));
        }
      }
    } else {
      const double *col_ptr = numeric_data + (col * rows);
      for (size_t row = 0; row < rows; ++row) {
        if (col_ptr[row] != 0.0) {
          sparse.push_back(static_cast<htm::UInt>(row));
        }
      }
    }

    active.setSparse(sparse);
    if (scalar_flags) {
      holder.tm->compute(active, learn_cfg.scalar_value, permanent_cfg.scalar_value);
    } else {
      holder.tm->compute(active, learn_cfg.at(col), permanent_cfg.at(col));
    }
    p[col] = static_cast<double>(holder.tm->anomaly);
  }

  return out;
}

mxArray *commandTMComputeBatchIndices(const mxArray *handle_arg, const mxArray *active_arg,
                                      const mxArray *learn_arg, const mxArray *permanent_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  if (!active_arg || !mxIsCell(active_arg)) {
    throw std::runtime_error("active_columns must be a cell array of numeric index vectors.");
  }

  const size_t batch_len = static_cast<size_t>(mxGetNumberOfElements(active_arg));
  const auto learn_cfg = asBoolBatchArg(learn_arg, batch_len, "learn");
  const auto permanent_cfg = asBoolBatchArg(permanent_arg, batch_len, "permanent");
  const bool scalar_flags = learn_cfg.is_scalar && permanent_cfg.is_scalar;

  mxArray *out = mxCreateDoubleMatrix(static_cast<mwSize>(batch_len), 1, mxREAL);
  double *p = mxGetPr(out);

  std::vector<htm::UInt> sparse;
  sparse.reserve(std::min<size_t>(holder.column_count, 64));
  SDR active({static_cast<htm::UInt>(holder.column_count)});

  for (size_t col = 0; col < batch_len; ++col) {
    const mxArray *col_indices = mxGetCell(active_arg, static_cast<mwIndex>(col));
    fillSparseIndexVector(col_indices, holder.column_count, "active_columns", sparse);
    active.setSparse(sparse);

    if (scalar_flags) {
      holder.tm->compute(active, learn_cfg.scalar_value, permanent_cfg.scalar_value);
    } else {
      holder.tm->compute(active, learn_cfg.at(col), permanent_cfg.at(col));
    }
    p[col] = static_cast<double>(holder.tm->anomaly);
  }

  return out;
}

mxArray *commandTMGetPredictedColumns(const mxArray *handle_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  const SDR predicted = holder.tm->getPredictedColumns();
  return makeIndexVector(predicted.getSparse());
}

mxArray *commandTMGetActiveCells(const mxArray *handle_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  SDR active_cells({static_cast<htm::UInt>(holder.tm->numberOfCells())});
  holder.tm->getActiveCells(active_cells);
  return makeIndexVector(active_cells.getSparse());
}

void commandTMMakePermanent(const mxArray *handle_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  holder.tm->make_current_network_permanent();
}

void commandTMReset(const mxArray *handle_arg) {
  auto &holder = lookupTM(asHandle(handle_arg, "tm_handle"));
  holder.tm->reset();
}

void commandTMDestroy(const mxArray *handle_arg) {
  tmRegistry().erase(asHandle(handle_arg, "tm_handle"));
}

using DispatchFn = void (*)(int, mxArray **, int, const mxArray **);

struct CommandDispatchEntry {
  const char *name;
  int exact_nrhs;
  const char *usage;
  DispatchFn fn;
};

void setPrimaryOutput(int nlhs, mxArray **plhs, mxArray *value) {
  if (nlhs > 0) {
    plhs[0] = value;
  } else {
    mxDestroyArray(value);
  }
}

void dispatchCleanup(int, mxArray **, int, const mxArray **) {
  cleanupRegistries();
}

void dispatchBridgeInfo(int nlhs, mxArray **plhs, int, const mxArray **) {
  setPrimaryOutput(nlhs, plhs, commandBridgeInfo());
}

void dispatchEncoderCreate(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandEncoderCreate(prhs[1]));
}

void dispatchEncoderEncode(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandEncoderEncode(prhs[1], prhs[2]));
}

void dispatchEncoderEncodeMany(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandEncoderEncodeMany(prhs[1], prhs[2]));
}

void dispatchEncoderEncodeManyIndices(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandEncoderEncodeManyIndices(prhs[1], prhs[2]));
}

void dispatchEncoderDestroy(int, mxArray **, int, const mxArray **prhs) {
  commandEncoderDestroy(prhs[1]);
}

void dispatchTMCreate(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandTMCreate(prhs[1]));
}

void dispatchTMCompute(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandTMCompute(prhs[1], prhs[2], prhs[3], prhs[4]));
}

void dispatchTMComputeBatch(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandTMComputeBatch(prhs[1], prhs[2], prhs[3], prhs[4]));
}

void dispatchTMComputeBatchIndices(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs,
                   commandTMComputeBatchIndices(prhs[1], prhs[2], prhs[3], prhs[4]));
}

void dispatchTMGetPredictedColumns(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandTMGetPredictedColumns(prhs[1]));
}

void dispatchTMGetActiveCells(int nlhs, mxArray **plhs, int, const mxArray **prhs) {
  setPrimaryOutput(nlhs, plhs, commandTMGetActiveCells(prhs[1]));
}

void dispatchTMMakePermanent(int, mxArray **, int, const mxArray **prhs) {
  commandTMMakePermanent(prhs[1]);
}

void dispatchTMReset(int, mxArray **, int, const mxArray **prhs) {
  commandTMReset(prhs[1]);
}

void dispatchTMDestroy(int, mxArray **, int, const mxArray **prhs) {
  commandTMDestroy(prhs[1]);
}

const CommandDispatchEntry *findDispatchEntry(const std::string &cmd) {
  static const CommandDispatchEntry kDispatch[] = {
      {"cleanup", -1, "", dispatchCleanup},
      {"bridge_info", -1, "", dispatchBridgeInfo},
      {"encoder_create", 2,
       "out = htm_ecgad_runner_mex('encoder_create', cfg)",
       dispatchEncoderCreate},
      {"encoder_encode", 3,
       "out = htm_ecgad_runner_mex('encoder_encode', handle, value)",
       dispatchEncoderEncode},
      {"encoder_encode_many", 3,
       "out = htm_ecgad_runner_mex('encoder_encode_many', handle, values)",
       dispatchEncoderEncodeMany},
      {"encoder_encode_many_indices", 3,
       "out = htm_ecgad_runner_mex('encoder_encode_many_indices', handle, values)",
       dispatchEncoderEncodeManyIndices},
      {"encoder_destroy", 2,
       "htm_ecgad_runner_mex('encoder_destroy', handle)",
       dispatchEncoderDestroy},
      {"tm_create", 2, "out = htm_ecgad_runner_mex('tm_create', cfg)",
       dispatchTMCreate},
      {"tm_compute", 5,
       "out = htm_ecgad_runner_mex('tm_compute', handle, active, learn, permanent)",
       dispatchTMCompute},
      {"tm_compute_batch", 5,
       "out = htm_ecgad_runner_mex('tm_compute_batch', handle, active, learn, permanent)",
       dispatchTMComputeBatch},
      {"tm_compute_batch_indices", 5,
       "out = htm_ecgad_runner_mex('tm_compute_batch_indices', handle, active_cells, learn, permanent)",
       dispatchTMComputeBatchIndices},
      {"tm_get_predicted_columns", 2,
       "out = htm_ecgad_runner_mex('tm_get_predicted_columns', handle)",
       dispatchTMGetPredictedColumns},
      {"tm_get_active_cells", 2,
       "out = htm_ecgad_runner_mex('tm_get_active_cells', handle)",
       dispatchTMGetActiveCells},
      {"tm_make_permanent", 2,
       "htm_ecgad_runner_mex('tm_make_permanent', handle)",
       dispatchTMMakePermanent},
      {"tm_reset", 2, "htm_ecgad_runner_mex('tm_reset', handle)",
       dispatchTMReset},
      {"tm_destroy", 2, "htm_ecgad_runner_mex('tm_destroy', handle)",
       dispatchTMDestroy}};

  static const std::unordered_map<std::string, const CommandDispatchEntry *> kDispatchMap = []() {
    std::unordered_map<std::string, const CommandDispatchEntry *> map;
    map.reserve(sizeof(kDispatch) / sizeof(kDispatch[0]));
    for (const auto &entry : kDispatch) {
      map.emplace(entry.name, &entry);
    }
    return map;
  }();

  auto it = kDispatchMap.find(cmd);
  if (it == kDispatchMap.end()) {
    return nullptr;
  }
  return it->second;
}

}  // namespace

void mexFunction(int nlhs, mxArray *plhs[], int nrhs, const mxArray *prhs[]) {
  try {
    ensureAtExitRegistered();

    if (nrhs < 1) {
      mexErrMsgIdAndTxt("htm_ecgad_runner_mex:BadInputCount",
                        "First input must be a bridge command string.");
    }

    const std::string cmd = asString(prhs[0], "command");
    const CommandDispatchEntry *entry = findDispatchEntry(cmd);
    if (!entry) {
      mexErrMsgIdAndTxt("htm_ecgad_runner_mex:UnknownCommand",
                        "Unknown bridge command: %s", cmd.c_str());
    }
    if (entry->exact_nrhs >= 0 && nrhs != entry->exact_nrhs) {
      if (entry->usage && std::strlen(entry->usage) > 0) {
        mexErrMsgIdAndTxt("htm_ecgad_runner_mex:BadInputCount",
                          "Usage: %s", entry->usage);
      }
      mexErrMsgIdAndTxt("htm_ecgad_runner_mex:BadInputCount",
                        "Unexpected input count for command: %s", cmd.c_str());
    }
    entry->fn(nlhs, plhs, nrhs, prhs);
  } catch (const std::exception &e) {
    mexErrMsgIdAndTxt("htm_ecgad_runner_mex:RuntimeError", "%s", e.what());
  } catch (...) {
    mexErrMsgIdAndTxt("htm_ecgad_runner_mex:RuntimeError",
                      "Unknown native bridge error.");
  }
}
