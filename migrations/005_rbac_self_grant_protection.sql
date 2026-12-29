ALTER TABLE permissions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS permissions_read_catalog ON permissions;
CREATE POLICY permissions_read_catalog ON permissions
  FOR SELECT
  USING (true);

DROP POLICY IF EXISTS tenant_isolation_user_roles_modify ON user_roles;
CREATE POLICY tenant_isolation_user_roles_modify ON user_roles
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_user_roles_update ON user_roles;
CREATE POLICY tenant_isolation_user_roles_update ON user_roles
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND has_permission('rbac.role.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_user_roles_delete ON user_roles;
CREATE POLICY tenant_isolation_user_roles_delete ON user_roles
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND user_id <> current_user_id()
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS role_permissions_modify ON role_permissions;
CREATE POLICY role_permissions_modify ON role_permissions
  FOR INSERT
  WITH CHECK (
    has_permission('rbac.role.manage')
    AND NOT EXISTS (
      SELECT 1
      FROM user_roles
      WHERE user_roles.tenant_id = current_tenant_id()
        AND user_roles.role_id = role_permissions.role_id
        AND user_roles.user_id = current_user_id()
    )
  );

DROP POLICY IF EXISTS role_permissions_update ON role_permissions;
CREATE POLICY role_permissions_update ON role_permissions
  FOR UPDATE
  USING (
    has_permission('rbac.role.manage')
    AND NOT EXISTS (
      SELECT 1
      FROM user_roles
      WHERE user_roles.tenant_id = current_tenant_id()
        AND user_roles.role_id = role_permissions.role_id
        AND user_roles.user_id = current_user_id()
    )
  )
  WITH CHECK (
    has_permission('rbac.role.manage')
    AND NOT EXISTS (
      SELECT 1
      FROM user_roles
      WHERE user_roles.tenant_id = current_tenant_id()
        AND user_roles.role_id = role_permissions.role_id
        AND user_roles.user_id = current_user_id()
    )
  );

DROP POLICY IF EXISTS role_permissions_delete ON role_permissions;
CREATE POLICY role_permissions_delete ON role_permissions
  FOR DELETE
  USING (
    has_permission('rbac.role.manage')
    AND NOT EXISTS (
      SELECT 1
      FROM user_roles
      WHERE user_roles.tenant_id = current_tenant_id()
        AND user_roles.role_id = role_permissions.role_id
        AND user_roles.user_id = current_user_id()
    )
  );
