/** Includes the legacy cohort in ordinary Admin read models when requested. */
const legacyFypAdminIntegration = bool.fromEnvironment(
  'GAINPATH_LEGACY_FYP_ADMIN_INTEGRATION',
  defaultValue: false,
);
