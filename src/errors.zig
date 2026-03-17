pub const AppError = error{
    InvalidSelection,
    EmptyInput,
    MissingFfmpeg,
    MissingFfprobe,
    MissingYtDlp,
    ExternalCommandFailed,
    PlaybackFailed,
    DependencyBootstrapFailed,
    UnsupportedDependencyBootstrap,
};
