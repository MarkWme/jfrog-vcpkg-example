#include <nlohmann/json.hpp>
#include <spdlog/spdlog.h>
#include <zlib.h>
#include <fmt/format.h>
#include <fmt/ranges.h>

#include <fstream>
#include <iostream>
#include <string>
#include <vector>

using json = nlohmann::json;

// Compresses a string with zlib and returns the compressed size (demonstrates
// zlib linkage for SBOM purposes — the transitive dep shows up in the SBOM).
static std::size_t compress_demo(const std::string& input) {
    std::vector<Bytef> out(compressBound(input.size()));
    uLongf out_len = out.size();
    compress(out.data(), &out_len,
             reinterpret_cast<const Bytef*>(input.data()), input.size());
    return out_len;
}

int main(int argc, char* argv[]) {
    spdlog::set_level(spdlog::level::info);
    spdlog::info("JFrog vcpkg SBOM demo — built with {} dependencies",
                 4 /* nlohmann-json, fmt, spdlog, zlib */);

    // Parse an optional JSON file passed on the command line, otherwise use
    // a built-in example that lists the vcpkg packages used by this project.
    json doc;
    if (argc > 1) {
        std::ifstream f(argv[1]);
        if (!f) {
            spdlog::error("Cannot open file: {}", argv[1]);
            return 1;
        }
        f >> doc;
    } else {
        doc = {
            {"project", "jfrog-vcpkg-demo"},
            {"version", "1.0.0"},
            {"dependencies", {
                {{"name", "nlohmann-json"}, {"version", "3.11.3"}, {"license", "MIT"}},
                {{"name", "fmt"},           {"version", "10.2.1"}, {"license", "MIT"}},
                {{"name", "spdlog"},        {"version", "1.13.0"}, {"license", "MIT"}},
                {{"name", "zlib"},          {"version", "1.3.1"},  {"license", "Zlib"}}
            }}
        };
    }

    // Pretty-print with nlohmann-json + fmt
    const std::string pretty = doc.dump(2);
    fmt::print("\n{}\n", pretty);

    // Demonstrate zlib linkage
    const std::size_t compressed = compress_demo(pretty);
    spdlog::info("JSON payload: {} bytes  →  {} bytes compressed (zlib {})",
                 pretty.size(), compressed, ZLIB_VERSION);

    // Print dependency summary
    if (doc.contains("dependencies") && doc["dependencies"].is_array()) {
        fmt::print("\n{:-<50}\n", "");
        fmt::print("{:<20} {:<12} {}\n", "Package", "Version", "License");
        fmt::print("{:-<50}\n", "");
        for (const auto& dep : doc["dependencies"]) {
            fmt::print("{:<20} {:<12} {}\n",
                dep.value("name",    "?"),
                dep.value("version", "?"),
                dep.value("license", "?"));
        }
        fmt::print("{:-<50}\n\n", "");
    }

    return 0;
}
