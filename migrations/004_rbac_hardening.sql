INSERT INTO permissions(code, description)
VALUES
  ('platform.tenant.manage', 'Manage platform tenant records'),
  ('rbac.role.manage', 'Manage roles and role permissions'),
  ('rbac.user.manage', 'Manage tenant users'),
  ('company.manage', 'Manage companies'),
  ('branch.manage', 'Manage branches')
ON CONFLICT (code) DO NOTHING;

CREATE OR REPLACE FUNCTION current_user_id()
RETURNS UUID LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public AS $$
DECLARE
  claims TEXT;
  claims_json JSONB;
BEGIN
  claims := NULLIF(current_setting('request.jwt.claims', true), '');
  IF claims IS NULL THEN
    RETURN NULL;
  END IF;
  claims_json := claims::jsonb;
  RETURN CASE
    WHEN claims_json ? 'user_id'
      THEN NULLIF(claims_json ->> 'user_id', '')::uuid
    ELSE NULL
  END;
EXCEPTION
  WHEN invalid_text_representation THEN
    RETURN NULL;
  WHEN invalid_parameter_value THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION has_permission(required_permission TEXT)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1
    FROM user_roles ur
    JOIN role_permissions rp ON rp.role_id = ur.role_id
    JOIN permissions p ON p.id = rp.permission_id
    WHERE ur.tenant_id = current_tenant_id()
      AND ur.user_id = current_user_id()
      AND p.code = required_permission
  );
$$;

DROP POLICY IF EXISTS tenant_isolation_companies ON companies;
CREATE POLICY tenant_isolation_companies_select ON companies
  FOR SELECT
  USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_companies_modify ON companies
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('company.manage')
  );
CREATE POLICY tenant_isolation_companies_update ON companies
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('company.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('company.manage')
  );
CREATE POLICY tenant_isolation_companies_delete ON companies
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('company.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_branches ON branches;
CREATE POLICY tenant_isolation_branches_select ON branches
  FOR SELECT
  USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_branches_modify ON branches
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
  );
CREATE POLICY tenant_isolation_branches_update ON branches
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
  );
CREATE POLICY tenant_isolation_branches_delete ON branches
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('branch.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_roles ON roles;
CREATE POLICY tenant_isolation_roles_select ON roles
  FOR SELECT
  USING (tenant_id = current_tenant_id());
CREATE POLICY tenant_isolation_roles_modify ON roles
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY tenant_isolation_roles_update ON roles
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY tenant_isolation_roles_delete ON roles
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_users ON users;
CREATE POLICY tenant_isolation_users_select ON users
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND (
      id = current_user_id()
      OR has_permission('rbac.user.manage')
    )
  );
CREATE POLICY tenant_isolation_users_modify ON users
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.user.manage')
  );
CREATE POLICY tenant_isolation_users_update ON users
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.user.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.user.manage')
  );
CREATE POLICY tenant_isolation_users_delete ON users
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.user.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_user_roles ON user_roles;
CREATE POLICY tenant_isolation_user_roles_select ON user_roles
  FOR SELECT
  USING (
    tenant_id = current_tenant_id()
    AND (
      user_id = current_user_id()
      OR has_permission('rbac.role.manage')
    )
  );
CREATE POLICY tenant_isolation_user_roles_modify ON user_roles
  FOR INSERT
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY tenant_isolation_user_roles_update ON user_roles
  FOR UPDATE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  )
  WITH CHECK (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY tenant_isolation_user_roles_delete ON user_roles
  FOR DELETE
  USING (
    tenant_id = current_tenant_id()
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS role_permissions_isolation ON role_permissions;
CREATE POLICY role_permissions_select ON role_permissions
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1
      FROM roles
      WHERE roles.id = role_permissions.role_id
        AND roles.tenant_id = current_tenant_id()
    )
  );
CREATE POLICY role_permissions_modify ON role_permissions
  FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM roles
      WHERE roles.id = role_permissions.role_id
        AND roles.tenant_id = current_tenant_id()
    )
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY role_permissions_update ON role_permissions
  FOR UPDATE
  USING (
    EXISTS (
      SELECT 1
      FROM roles
      WHERE roles.id = role_permissions.role_id
        AND roles.tenant_id = current_tenant_id()
    )
    AND has_permission('rbac.role.manage')
  )
  WITH CHECK (
    EXISTS (
      SELECT 1
      FROM roles
      WHERE roles.id = role_permissions.role_id
        AND roles.tenant_id = current_tenant_id()
    )
    AND has_permission('rbac.role.manage')
  );
CREATE POLICY role_permissions_delete ON role_permissions
  FOR DELETE
  USING (
    EXISTS (
      SELECT 1
      FROM roles
      WHERE roles.id = role_permissions.role_id
        AND roles.tenant_id = current_tenant_id()
    )
    AND has_permission('rbac.role.manage')
  );

DROP POLICY IF EXISTS tenant_isolation_tenants ON tenants;
CREATE POLICY tenant_isolation_tenants_select ON tenants
  FOR SELECT
  USING (id = current_tenant_id());
CREATE POLICY tenant_isolation_tenants_modify ON tenants
  FOR INSERT
  WITH CHECK (has_permission('platform.tenant.manage'));
CREATE POLICY tenant_isolation_tenants_update ON tenants
  FOR UPDATE
  USING (has_permission('platform.tenant.manage'))
  WITH CHECK (has_permission('platform.tenant.manage'));
CREATE POLICY tenant_isolation_tenants_delete ON tenants
  FOR DELETE
  USING (has_permission('platform.tenant.manage'));
