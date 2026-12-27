// SPDX-License-Identifier: MIT
// Pure Rust entry driver for the byte-identical workload.rs benchmark file.
// workload.rs defines `pub fn main() -> u8`; rustc compiles both files without
// modifying a single byte of workload.rs.
mod workload;

fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(workload::main())
}
