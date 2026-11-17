{...}: {
  # Workarounds for packages broken in nixpkgs itself. Each entry names the
  # upstream cause and the condition under which it can be dropped.
  flake.modules.nixos.nixpkgs-overrides = {...}: {
    nixpkgs.overlays = [
      (_final: prev: {
        pythonPackagesExtensions =
          prev.pythonPackagesExtensions
          ++ [
            (_pyFinal: pyPrev: {
              # graphql-core 3.2.13 emits an extra `kind` field in the
              # introspection query, so gql 4.0.0's tests — which assert the
              # query text and the AST node locations derived from it —
              # mismatch. Runtime behaviour is unaffected. Fixed upstream in
              # gql 4.4.0; drop once nixpkgs ships >= 4.4.0.
              gql = pyPrev.gql.overridePythonAttrs (old: {
                disabledTests =
                  (old.disabledTests or [])
                  ++ [
                    "test_get_introspection_query_ast"
                    "test_node_tree_with_loc"
                  ];
              });
            })
          ];
      })
    ];
  };
}
