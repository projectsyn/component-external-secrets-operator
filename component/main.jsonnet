// main template for external-secrets-operator
local kap = import 'lib/kapitan.libjsonnet';
local kube = import 'lib/kube.libjsonnet';
local inv = kap.inventory();
// The hiera parameters for the component
local params = inv.parameters.external_secrets_operator;

local ambient_token_mitigation = [
  {
    apiVersion: 'admissionregistration.k8s.io/v1',
    kind: 'ValidatingAdmissionPolicy',
    metadata: {
      name: 'syn-eso-require-explicit-auth-identity',
      annotations: {
        'syn.tools/description': |||
          This admission policy mitigates CVE-2026-130877 which describes how
          users that are allowed to create `SecretStore` resources can cause
          ESO to send the controller ServiceAccount token (which has
          cluster-wide permissions to manage secrets) to an
          attacker-controlled URL. The policy enforces that all custom
          resources (secretstores,clustersecretstores,vaultdynamicsecrets and
          clustergenerators) are configured with an explicit service account
          or secret reference.
        |||,
        'syn.tools/cve': 'CVE-2026-130877',
      },
    },
    spec: {
      failurePolicy: 'Fail',
      matchConstraints: {
        resourceRules: [
          {
            apiGroups: [ 'external-secrets.io' ],
            apiVersions: [ '*' ],
            operations: [ 'CREATE', 'UPDATE' ],
            resources: [ 'secretstores', 'clustersecretstores' ],
          },
          {
            apiGroups: [ 'generators.external-secrets.io' ],
            apiVersions: [ '*' ],
            operations: [ 'CREATE', 'UPDATE' ],
            resources: [ 'vaultdynamicsecrets', 'clustergenerators' ],
          },
        ],
      },
      variables: [
        {
          name: 'vault',
          expression: |||
            has(object.spec) && has(object.spec.provider) && has(object.spec.provider.vault)
              ? object.spec.provider.vault
              : (has(object.spec) && has(object.spec.provider) && has(object.spec.provider.server)
                  ? object.spec.provider
                  : (has(object.spec) && has(object.spec.generator)
                    && has(object.spec.generator.vaultDynamicSecretSpec)
                    && has(object.spec.generator.vaultDynamicSecretSpec.provider)
                    ? object.spec.generator.vaultDynamicSecretSpec.provider
                    : null))
          |||,
        },
        {
          name: 'vaultK8sAuth',
          expression: |||
            variables.vault != null && has(variables.vault.auth) && has(variables.vault.auth.kubernetes)
              ? variables.vault.auth.kubernetes
              : null
          |||,
        },
        {
          name: 'akeylessK8sAuth',
          expression: |||
            has(object.spec) && has(object.spec.provider) && has(object.spec.provider.akeyless)
              && has(object.spec.provider.akeyless.authSecretRef)
              && has(object.spec.provider.akeyless.authSecretRef.kubernetesAuth)
                ? object.spec.provider.akeyless.authSecretRef.kubernetesAuth
                : null
          |||,
        },
        {
          name: 'vaultAmbient',
          expression: |||
            variables.vaultK8sAuth != null
            && !has(variables.vaultK8sAuth.secretRef)
            && !has(variables.vaultK8sAuth.serviceAccountRef)
          |||,
        },
        {
          name: 'akeylessAmbient',
          expression: |||
            variables.akeylessK8sAuth != null
            && !has(variables.akeylessK8sAuth.secretRef)
            && !has(variables.akeylessK8sAuth.serviceAccountRef)
          |||,
        },
      ],
      validations: [
        {
          expression: '!(variables.vaultAmbient || variables.akeylessAmbient)',
          reason: 'Forbidden',
          messageExpression: "'This ' + request.kind.kind + ' uses Kubernetes authentication without specifying ' + 'secretRef or serviceAccountRef. The External Secrets operand would then authenticate ' + 'to spec.provider...server using its own ServiceAccount token, which holds cluster-wide ' + 'access to Secrets. Set auth.kubernetes.serviceAccountRef (preferred) or auth.kubernetes.secretRef.'",
        },
      ],
    },
  },
  {
    apiVersion: 'admissionregistration.k8s.io/v1',
    kind: 'ValidatingAdmissionPolicyBinding',
    metadata: {
      name: 'syn-eso-require-explicit-auth-identity',
      annotations: {
        'syn.tools/description':
          'See the referenced policy for a detailed description.',
        'syn.tools/cve': 'CVE-2026-130877',
      },
    },
    spec: {
      policyName: 'syn-eso-require-explicit-auth-identity',
      validationActions: [ 'Deny' ],
    },
  },
];

// Define outputs below
{
  '00_namespace': kube.Namespace(params.namespace) {
    metadata+: {
      labels+:
        {
          'openshift.io/cluster-monitoring': 'true',
        } + params.namespaceLabels,
      annotations+:
        {
          'syn.tools/source': 'https://github.com/projectsyn/component-external-secrets-operator.git',
        }
        + params.namespaceAnnotations,
    },
  },
  '99_ambient_token_mitigation': ambient_token_mitigation,
}
