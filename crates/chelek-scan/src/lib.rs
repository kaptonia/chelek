#![forbid(unsafe_code)]

pub mod bare;
pub mod codes;
pub mod fault;
pub mod find;
pub mod founding;
pub mod history;
pub mod kept;
pub mod reading;
pub mod strangers;
pub mod succession;

pub mod mark {
    pub const FEATURE: chelek_literals::trace::Feature = chelek_literals::trace::Feature::A6;

    #[inline]
    pub fn mark(feature: chelek_literals::trace::Feature) {
        chelek_literals::trace::mark(feature);
    }
}
