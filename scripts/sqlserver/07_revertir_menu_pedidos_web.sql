/*
  AGRO-VETZO - Revertir la opcion de menu "Pedidos Web" (SQL Server 2012, base Piroy)

  Deshace 07_menu_pedidos_web.sql. Borra las 3 filas de menu (1 en MENUOP, 2 en MENUDPTO) SOLO si:
    - la ultima constancia de seguridad.auditoria para 'menu_pedidos_web' es una instalacion ('INSTALAR');
    - esa constancia se lee bien y describe exactamente 1 fila de MENUOP y 2 filas de MENUDPTO (idtable distintos);
    - las filas actuales con menupad 2000 / menupop 2005 son exactamente esas, con los mismos valores (comparacion
      exacta, binaria), sin filas de mas ni de menos.
  Si algo no coincide, no borra nada y avisa (revisar a mano). Si coincide, borra y deja constancia 'REVERTIR'.

  Correr en una ventana nueva de SSMS (autocommit).
  ORDEN DE REVERSION: 1) los puestos cierran el sistema, 2) este script, 3) EXE anterior, 4) vuelven a entrar.
*/
SET NOCOUNT ON;

-- Debe correrse en una sesion en autocommit: sin transaccion abierta ni IMPLICIT_TRANSACTIONS (bit 2 de @@OPTIONS),
-- para no confirmar ni deshacer trabajo ajeno de la misma ventana de SSMS.
IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 2
BEGIN
    RAISERROR('Hay una transaccion abierta o IMPLICIT_TRANSACTIONS esta activo en esta sesion. Abra una ventana nueva de SSMS. No se hizo ningun cambio.', 16, 1);
    RETURN;
END

SET XACT_ABORT ON;

DECLARE @base_esperada sysname = N'Piroy';   -- nombre exacto de la base

BEGIN TRY
    IF DB_NAME() <> @base_esperada
        THROW 50011, 'Base equivocada: elija la base Piroy en la barra de SSMS (o ajuste @base_esperada si es la copia de prueba). No se hizo ningun cambio.', 1;

    BEGIN TRANSACTION;

    DECLARE @rc int;
    EXEC @rc = sp_getapplock @Resource = N'menu_pedidos_web', @LockMode = N'Exclusive',
                             @LockOwner = N'Transaction', @LockTimeout = 5000;
    IF @rc < 0
        THROW 50012, 'Otra sesion esta instalando o revirtiendo el menu de Pedidos Web. No se hizo ningun cambio.', 1;

    -- 1. Ultima constancia
    DECLARE @id_aud int, @accion varchar(20), @datos nvarchar(max), @x xml;
    SELECT TOP (1) @id_aud = id_auditoria, @accion = accion, @datos = datos_nuevos
    FROM seguridad.auditoria WITH (UPDLOCK, HOLDLOCK)
    WHERE tabla = 'MENUOP' AND id_registro = 'menu_pedidos_web'
    ORDER BY id_auditoria DESC;

    IF @id_aud IS NULL OR @accion <> 'INSTALAR'
        THROW 50013, 'No hay una instalacion vigente registrada en seguridad.auditoria. No se borra nada.', 1;

    SET @x = CAST(@datos AS xml);   -- si no es XML valido, el error va al CATCH y no se borra nada
    IF @x IS NULL
        THROW 50014, 'La constancia de instalacion no se puede leer. No se borra nada.', 1;

    -- 2. Imagen registrada
    DECLARE @img_op TABLE (idtable int, menupad numeric(18,0), menupop numeric(18,0), nommenu char(20),
                           descri char(50), orden char(40), menuhijo numeric(18,0));
    DECLARE @img_dp TABLE (idtable int, usu_dpto char(15), menupad numeric(18,0), menupop numeric(18,0),
                           agregar int, borrar int, modificar int);

    INSERT INTO @img_op (idtable, menupad, menupop, nommenu, descri, orden, menuhijo)
    SELECT n.value('@idtable', 'int'), n.value('@menupad', 'numeric(18,0)'), n.value('@menupop', 'numeric(18,0)'),
           n.value('@nommenu', 'char(20)'), n.value('@descri', 'char(50)'), n.value('@orden', 'char(40)'),
           n.value('@menuhijo', 'numeric(18,0)')
    FROM @x.nodes('/menu_pedidos_web/menuop') AS t(n);

    INSERT INTO @img_dp (idtable, usu_dpto, menupad, menupop, agregar, borrar, modificar)
    SELECT n.value('@idtable', 'int'), n.value('@usu_dpto', 'char(15)'), n.value('@menupad', 'numeric(18,0)'),
           n.value('@menupop', 'numeric(18,0)'), n.value('@agregar', 'int'), n.value('@borrar', 'int'), n.value('@modificar', 'int')
    FROM @x.nodes('/menu_pedidos_web/menudpto') AS t(n);

    IF (SELECT COUNT(*) FROM @img_op) <> 1
    OR (SELECT COUNT(*) FROM @img_dp) <> 2
    OR (SELECT COUNT(DISTINCT idtable) FROM @img_dp) <> 2
    OR (SELECT COUNT(DISTINCT usu_dpto) FROM @img_dp) <> 2
    OR EXISTS (SELECT 1 FROM @img_op WHERE idtable IS NULL OR menupad IS NULL OR menupop IS NULL OR nommenu IS NULL
                                        OR descri IS NULL OR orden IS NULL OR menuhijo IS NULL)
    OR EXISTS (SELECT 1 FROM @img_dp WHERE idtable IS NULL OR usu_dpto IS NULL OR menupad IS NULL OR menupop IS NULL
                                        OR agregar IS NULL OR borrar IS NULL OR modificar IS NULL)
        THROW 50015, 'La constancia de instalacion esta incompleta o duplicada. No se borra nada.', 1;

    -- 3. Filas actuales (bloqueadas hasta el COMMIT)
    DECLARE @act_op TABLE (idtable int, menupad numeric(18,0), menupop numeric(18,0), nommenu char(20),
                           descri char(50), orden char(40), menuhijo numeric(18,0));
    DECLARE @act_dp TABLE (idtable int, usu_dpto char(15), menupad numeric(18,0), menupop numeric(18,0),
                           agregar int, borrar int, modificar int);

    INSERT INTO @act_op (idtable, menupad, menupop, nommenu, descri, orden, menuhijo)
    SELECT idtable, menupad, menupop, nommenu, descri, orden, menuhijo
    FROM dbo.MENUOP WITH (UPDLOCK, HOLDLOCK)
    WHERE menupad = 2000 AND menupop = 2005;

    INSERT INTO @act_dp (idtable, usu_dpto, menupad, menupop, agregar, borrar, modificar)
    SELECT idtable, usu_dpto, menupad, menupop, agregar, borrar, modificar
    FROM dbo.MENUDPTO WITH (UPDLOCK, HOLDLOCK)
    WHERE menupad = 2000 AND menupop = 2005;

    -- 4. Correspondencia exacta uno a uno (texto: comparacion binaria y misma longitud; NULL = diferencia)
    DECLARE @coinc_op int, @coinc_dp int;

    SELECT @coinc_op = COUNT(*)
    FROM @act_op a JOIN @img_op i ON i.idtable = a.idtable
    WHERE a.menupad = i.menupad AND a.menupop = i.menupop AND a.menuhijo = i.menuhijo
      AND a.nommenu COLLATE Latin1_General_BIN2 = i.nommenu COLLATE Latin1_General_BIN2 AND DATALENGTH(a.nommenu) = DATALENGTH(i.nommenu)
      AND a.descri  COLLATE Latin1_General_BIN2 = i.descri  COLLATE Latin1_General_BIN2 AND DATALENGTH(a.descri)  = DATALENGTH(i.descri)
      AND a.orden   COLLATE Latin1_General_BIN2 = i.orden   COLLATE Latin1_General_BIN2 AND DATALENGTH(a.orden)   = DATALENGTH(i.orden);

    SELECT @coinc_dp = COUNT(*)
    FROM @act_dp a JOIN @img_dp i ON i.idtable = a.idtable
    WHERE a.menupad = i.menupad AND a.menupop = i.menupop
      AND a.agregar = i.agregar AND a.borrar = i.borrar AND a.modificar = i.modificar
      AND a.usu_dpto COLLATE Latin1_General_BIN2 = i.usu_dpto COLLATE Latin1_General_BIN2 AND DATALENGTH(a.usu_dpto) = DATALENGTH(i.usu_dpto);

    IF (SELECT COUNT(*) FROM @act_op) <> 1 OR (SELECT COUNT(*) FROM @act_dp) <> 2
    OR @coinc_op <> 1 OR @coinc_dp <> 2
    OR EXISTS (SELECT 1 FROM @act_op a WHERE NOT EXISTS (SELECT 1 FROM @img_op i WHERE i.idtable = a.idtable))
    OR EXISTS (SELECT 1 FROM @img_op i WHERE NOT EXISTS (SELECT 1 FROM @act_op a WHERE a.idtable = i.idtable))
    OR EXISTS (SELECT 1 FROM @act_dp a WHERE NOT EXISTS (SELECT 1 FROM @img_dp i WHERE i.idtable = a.idtable))
    OR EXISTS (SELECT 1 FROM @img_dp i WHERE NOT EXISTS (SELECT 1 FROM @act_dp a WHERE a.idtable = i.idtable))
        THROW 50016, 'Las filas de menu 2000/2005 no coinciden con las instaladas (cambiaron o hay otras). No se borra nada: revisar a mano.', 1;

    -- 5. Borrado (hijo antes que padre) con verificacion de cantidades
    DELETE d FROM dbo.MENUDPTO d JOIN @act_dp a ON a.idtable = d.idtable;
    IF @@ROWCOUNT <> 2
        THROW 50017, 'No se borraron exactamente 2 filas de MENUDPTO. Se deshace todo.', 1;

    DELETE m FROM dbo.MENUOP m JOIN @act_op a ON a.idtable = m.idtable;
    IF @@ROWCOUNT <> 1
        THROW 50018, 'No se borro exactamente 1 fila de MENUOP. Se deshace todo.', 1;

    INSERT INTO seguridad.auditoria (tabla, id_registro, accion, datos_anteriores, datos_nuevos, id_usuario, usuario, maquina, ip)
    VALUES ('MENUOP', 'menu_pedidos_web', 'REVERTIR', @datos, NULL, NULL, LEFT(SUSER_SNAME(), 50), LEFT(HOST_NAME(), 50), NULL);

    COMMIT TRANSACTION;
    PRINT 'Opcion Ventas > Pedidos Web retirada (1 fila de MENUOP y 2 de MENUDPTO borradas, constancia REVERTIR en seguridad.auditoria).';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
