/*
  AGRO-VETZO - Opcion de menu "Pedidos Web" en el sistema VFP (SQL Server 2012, base Piroy)

  Agrega la opcion Ventas > Pedidos Web, que abre el visor de pedidos de la web (SOLO LECTURA,
  formulario Prg\frm_pedidos_web.prg del proyecto RanchoPiroy), para los departamentos
  ADMINISTRADOR y MENUOPERA:
    - MENUOP   : 1 fila  (menupad 2000 = Ventas, menupop 2005, orden 'do frm_pedidos_web')
    - MENUDPTO : 2 filas (ADMINISTRADOR y MENUOPERA, agregar/borrar/modificar = 1, igual que Registro de Ventas)
  No crea tablas ni columnas. No toca pedidos, ventas ni stock.

  Todo o nada:
    - si ya existe CUALQUIER fila con menupad 2000 / menupop 2005 (en MENUOP o en MENUDPTO) no hace nada y avisa;
    - deja constancia en seguridad.auditoria (accion 'INSTALAR') con la imagen exacta de las 3 filas creadas;
      la reversion (07_revertir_menu_pedidos_web.sql) solo borra filas que coincidan con esa constancia.

  ORDEN DE DESPLIEGUE: primero el EXE nuevo (con frm_pedidos_web.prg) en todos los puestos, despues este script,
  despues los usuarios vuelven a entrar al sistema (el menu se arma al iniciar sesion).
  Antes de correr: respaldo de Piroy. Correr en una ventana nueva de SSMS (autocommit). Correr con un login que pueda leer/escribir MENUOP, MENUDPTO y seguridad.auditoria.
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

DECLARE @base_esperada sysname = N'Piroy';   -- nombre exacto de la base donde se instala

BEGIN TRY
    IF DB_NAME() <> @base_esperada
        THROW 50001, 'Base equivocada: elija la base Piroy en la barra de SSMS (o ajuste @base_esperada si es la copia de prueba). No se hizo ningun cambio.', 1;

    BEGIN TRANSACTION;

    DECLARE @rc int;
    EXEC @rc = sp_getapplock @Resource = N'menu_pedidos_web', @LockMode = N'Exclusive',
                             @LockOwner = N'Transaction', @LockTimeout = 5000;
    IF @rc < 0
        THROW 50002, 'Otra sesion esta instalando o revirtiendo el menu de Pedidos Web. No se hizo ningun cambio.', 1;

    -- La opcion no debe existir de ninguna forma (bloqueo hasta el COMMIT: tablas de menu muy chicas)
    IF EXISTS (SELECT 1 FROM dbo.MENUOP   WITH (UPDLOCK, HOLDLOCK) WHERE menupad = 2000 AND menupop = 2005)
    OR EXISTS (SELECT 1 FROM dbo.MENUDPTO WITH (UPDLOCK, HOLDLOCK) WHERE menupad = 2000 AND menupop = 2005)
        THROW 50003, 'Ya existe una opcion de menu 2000/2005. No se hizo ningun cambio: revisar a mano antes de seguir.', 1;

    -- El menu padre Ventas (pad 2 -> popup 2000) debe existir
    IF NOT EXISTS (SELECT 1 FROM dbo.MENUOP WHERE menupad = 2 AND menupop = 0 AND menuhijo = 2000)
        THROW 50004, 'No se encontro el menu Ventas (menupad 2, menuhijo 2000). No se hizo ningun cambio.', 1;

    DECLARE @menuop TABLE (idtable int NOT NULL, menupad numeric(18,0), menupop numeric(18,0), nommenu char(20),
                           descri char(50), orden char(40), menuhijo numeric(18,0));
    DECLARE @menudpto TABLE (idtable int NOT NULL, usu_dpto char(15), menupad numeric(18,0), menupop numeric(18,0),
                             agregar int, borrar int, modificar int);

    INSERT INTO dbo.MENUOP (menupad, menupop, nommenu, descri, orden, menuhijo)
    OUTPUT inserted.idtable, inserted.menupad, inserted.menupop, inserted.nommenu, inserted.descri, inserted.orden, inserted.menuhijo
    INTO @menuop (idtable, menupad, menupop, nommenu, descri, orden, menuhijo)
    VALUES (2000, 2005, 'Pedidos Web', 'Pedidos Web', 'do frm_pedidos_web', 0);

    INSERT INTO dbo.MENUDPTO (usu_dpto, menupad, menupop, agregar, borrar, modificar)
    OUTPUT inserted.idtable, inserted.usu_dpto, inserted.menupad, inserted.menupop, inserted.agregar, inserted.borrar, inserted.modificar
    INTO @menudpto (idtable, usu_dpto, menupad, menupop, agregar, borrar, modificar)
    VALUES ('ADMINISTRADOR', 2000, 2005, 1, 1, 1),
           ('MENUOPERA',     2000, 2005, 1, 1, 1);

    IF (SELECT COUNT(*) FROM @menuop) <> 1 OR (SELECT COUNT(*) FROM @menudpto) <> 2
        THROW 50005, 'No se insertaron exactamente 1 + 2 filas. Se deshace todo.', 1;

    -- Constancia para la reversion: imagen exacta de las 3 filas (incluye sus idtable)
    INSERT INTO seguridad.auditoria (tabla, id_registro, accion, datos_anteriores, datos_nuevos, id_usuario, usuario, maquina, ip)
    VALUES ('MENUOP', 'menu_pedidos_web', 'INSTALAR', NULL,
            CAST((SELECT (SELECT idtable, menupad, menupop, nommenu, descri, orden, menuhijo
                          FROM @menuop FOR XML RAW('menuop'), TYPE),
                         (SELECT idtable, usu_dpto, menupad, menupop, agregar, borrar, modificar
                          FROM @menudpto FOR XML RAW('menudpto'), TYPE)
                  FOR XML PATH('menu_pedidos_web'), TYPE) AS nvarchar(max)),
            NULL, LEFT(SUSER_SNAME(), 50), LEFT(HOST_NAME(), 50), NULL);

    COMMIT TRANSACTION;
    PRINT 'Opcion Ventas > Pedidos Web instalada (1 fila en MENUOP, 2 en MENUDPTO, constancia en seguridad.auditoria).';
    PRINT 'Los usuarios deben salir y volver a entrar al sistema para ver la opcion.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
