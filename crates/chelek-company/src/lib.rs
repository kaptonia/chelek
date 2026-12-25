#![forbid(unsafe_code)]

pub mod claim;
pub mod copy;
pub mod kept;
pub mod office;
pub mod register;

pub mod mark {
    pub const FEATURE: chelek_literals::trace::Feature = chelek_literals::trace::Feature::A6;

    #[inline]
    pub fn mark(feature: chelek_literals::trace::Feature) {
        chelek_literals::trace::mark(feature);
    }
}
