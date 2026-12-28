use anyhow::{anyhow, Result};
use serde_json::Value;
use std::process::Output;

#[allow(dead_code)]
mod upstream {
    use super::*;
    include!("../rusttube/inventory.rs");

    pub(crate) fn parse(id: &str, output: &Output) -> Result<StreamInfo> {
        ytdlp_inventory(id, output)
    }
}

pub(crate) use upstream::{
    is_avc, is_hdr_codecs, is_unavailable, needs_sign_in, parse, quality_class,
    verification_requested, StreamInfo,
};
