using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Data.Common;
using System.Diagnostics.Eventing.Reader;
using System.Drawing;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

using CapaEntidad;
using CapaNegocio;


using CapaPresentacion.Utilidades;

namespace CapaPresentacion
{
    public partial class frmUsuarios : Form
    {
        private readonly Usuario usuarioActual;
        private FontAwesome.Sharp.IconButton btnPermisosWeb;

        public frmUsuarios()
            : this(null)
        {
        }

        public frmUsuarios(Usuario actor)
        {
            usuarioActual = actor;
            InitializeComponent();
            ExperienciaUsuario.Aplicar(this, txtDocumento, txtBusqueda);
            CrearBotonPermisosWeb();
        }

        private void CrearBotonPermisosWeb()
        {
            btnPermisosWeb = new FontAwesome.Sharp.IconButton
            {
                Name = "btnPermisosWeb", Text = "Accesos web",
                IconChar = FontAwesome.Sharp.IconChar.Globe, IconColor = System.Drawing.Color.White,
                IconFont = FontAwesome.Sharp.IconFont.Auto, IconSize = 18,
                TextImageRelation = TextImageRelation.ImageBeforeText,
                BackColor = System.Drawing.Color.FromArgb(31, 111, 166), ForeColor = System.Drawing.Color.White,
                FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand,
                Size = new System.Drawing.Size(150, btnCancelar.Height),
                Anchor = AnchorStyles.Top | AnchorStyles.Left,
                Enabled = usuarioActual != null && (usuarioActual.EsAdministradorPrincipal || usuarioActual.EsSuperAdministradorWeb)
            };
            btnPermisosWeb.FlatAppearance.BorderSize = 0;
            btnPermisosWeb.Click += btnPermisosWeb_Click;
            Controls.Add(btnPermisosWeb);
            btnPermisosWeb.BringToFront();
            Resize += (s, e) => AjustarBarraBusqueda();
            AjustarBarraBusqueda();
        }

        private void AjustarBarraBusqueda()
        {
            if (IsDisposed || btnPermisosWeb == null) return;
            label10.Width = Math.Max(250, ClientSize.Width - label10.Left - 17);
            ExperienciaUsuario.AlinearBusqueda(label10, label11, cboBuscar, txtBusqueda, btnBuscar,
                btnCancelar, btnPermisosWeb);
            label10.Height = btnCancelar.Bottom - label10.Top + 5;
        }

        private void btnPermisosWeb_Click(object sender, EventArgs e)
        {
            if (usuarioActual == null || (!usuarioActual.EsAdministradorPrincipal && !usuarioActual.EsSuperAdministradorWeb)) return;
            using (var modal = new CapaPresentacion.Modales.mdPermisosWeb(usuarioActual))
                modal.ShowDialog(this);
        }

        private void frmUsuarios_Load(object sender, EventArgs e)
        {
            cboEstado.Items.Add(new OpcionCombo() { Valor = 1, Texto = "Activo" });
            cboEstado.Items.Add(new OpcionCombo() { Valor = 0, Texto = "Inactivo" });
            cboEstado.DisplayMember = "Texto";
            cboEstado.ValueMember = "Valor";
            cboEstado.SelectedIndex = 0;

            List<Rol> listaRol = new CN_Rol().Listar();

            foreach (Rol item in listaRol) 
            {
                cboRol.Items.Add(new OpcionCombo() { Valor = item.IdRol, Texto = item.Descripcion});
            }
            cboRol.DisplayMember = "Texto";
            cboRol.ValueMember = "Valor";
            cboRol.SelectedIndex = 0;
            cboRol.Enabled = usuarioActual != null && usuarioActual.EsAdministradorPrincipal;
            if (usuarioActual == null || !usuarioActual.EsAdministradorPrincipal) SeleccionarRolEmpleado();

            foreach(DataGridViewColumn columna in dgvData.Columns) {
                if(columna.Visible == true && columna.Name!= "btnSeleccionar")
                {
                    cboBuscar.Items.Add(new OpcionCombo() { Valor = columna.Name, Texto = columna.HeaderText });
                }    
            }
            cboBuscar.DisplayMember = "Texto";
            cboBuscar.ValueMember = "Valor";
            cboBuscar.SelectedIndex = 0;

            //Mostrar todos los usuarios:
            List<Usuario> listaUsuarios = new CN_Usuario().Listar();

            foreach (Usuario item in listaUsuarios)
            {
                dgvData.Rows.Add(new object[] { "",item.IdUsuario, item.Documento, item.NombreCompleto, item.Correo, item.Clave,
                item.oRol.IdRol,
                item.oRol.Descripcion,
                item.Estado == true ? 1 :0,
                item.Estado == true? "Activo":"Inactivo"
                });
            }
            dgvData.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.AllCells;
        }

        private void btnGuardar_Click(object sender, EventArgs e)
        {
            if (usuarioActual == null || (!usuarioActual.EsAdministradorPrincipal && !usuarioActual.EsSuperAdministradorWeb))
            {
                CapaPresentacion.DialogoSistema.Show("No tienes permiso para administrar usuarios.", "Acceso restringido", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            string mensaje = string.Empty;
            Usuario objUsuario = new Usuario()
            {
                IdUsuario = Convert.ToInt32(txtId.Text),
                Documento = txtDocumento.Text,
                NombreCompleto = txtNombreCompleto.Text,
                Correo = txtCorreo.Text,
                Clave = txtClave.Text,
                oRol = new Rol() { IdRol = Convert.ToInt32(((OpcionCombo)cboRol.SelectedItem).Valor) },
                Estado = Convert.ToInt32(((OpcionCombo)cboEstado.SelectedItem).Valor) == 1 ? true : false
            };
            if(objUsuario.IdUsuario == 0 && txtClave.Text == txtClaveConfirmar.Text)
            {
                if (!usuarioActual.EsAdministradorPrincipal && !RolSeleccionadaEsEmpleado())
                {
                    CapaPresentacion.DialogoSistema.Show("Solo el administrador principal puede asignar el rol Administrador.", "Acceso restringido", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    return;
                }

                int idusuariogenerado = new CN_Usuario().Registrar(objUsuario, usuarioActual.IdUsuario, out mensaje);

                if (mensaje == string.Empty && idusuariogenerado != 0)
                {
                    
                    CapaPresentacion.DialogoSistema.ShowSuccess("Usuario registrado correctamente.");
                    dgvData.Rows.Add("", txtId.Text, txtDocumento.Text, txtNombreCompleto.Text, txtCorreo.Text,
                        txtClave.Text,
                        ((OpcionCombo)cboRol.SelectedItem).Valor.ToString(),
                        ((OpcionCombo)cboRol.SelectedItem).Texto.ToString(),
                        ((OpcionCombo)cboEstado.SelectedItem).Valor.ToString(),
                        ((OpcionCombo)cboEstado.SelectedItem).Texto.ToString()
                    );
                    dgvData.Rows.Clear();
                    List<Usuario> listaUsuarios = new CN_Usuario().Listar();

                    foreach (Usuario item in listaUsuarios)
                    {
                        dgvData.Rows.Add(new object[] { "",item.IdUsuario, item.Documento, item.NombreCompleto, item.Correo, item.Clave,
                        item.oRol.IdRol,
                        item.oRol.Descripcion,
                        item.Estado == true ? 1 :0,
                        item.Estado == true? "Activo":"Inactivo"
                        });
                    }
                    LimpiarTxt();
                }
                else
                {
                    CapaPresentacion.DialogoSistema.Show(mensaje, "Error del Registro", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                }   
            }
            else
            {
                if (txtClave.Text == txtClaveConfirmar.Text)
                {
                    Usuario objetivo = new CN_Usuario().Listar().FirstOrDefault(x => x.IdUsuario == objUsuario.IdUsuario);
                    if (!usuarioActual.EsAdministradorPrincipal && objetivo != null &&
                        (objetivo.EsAdministradorPrincipal || objetivo.EsSuperAdministradorWeb ||
                         (objetivo.oRol != null && string.Equals(objetivo.oRol.Descripcion, "ADMINISTRADOR", StringComparison.OrdinalIgnoreCase))))
                    {
                        CapaPresentacion.DialogoSistema.Show("Solo el administrador principal puede editar otra cuenta administradora.", "Acceso restringido", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }
                    if (!usuarioActual.EsAdministradorPrincipal && !RolSeleccionadaEsEmpleado())
                    {
                        CapaPresentacion.DialogoSistema.Show("Solo el administrador principal puede asignar el rol Administrador.", "Acceso restringido", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }
                    bool resultado = new CN_Usuario().Editar(objUsuario, usuarioActual.IdUsuario, out mensaje);
                    if (resultado)
                    {
                        DataGridViewRow row = dgvData.Rows[Convert.ToInt32(txtIndice.Text)];
                        row.Cells["IdUsuario"].Value = txtId.Text;
                        row.Cells["Documento"].Value = txtDocumento.Text;
                        row.Cells["NombreCompleto"].Value = txtNombreCompleto.Text;
                        row.Cells["Correo"].Value = txtCorreo.Text;
                        row.Cells["Clave"].Value = txtClave.Text;
                        row.Cells["IdRol"].Value = ((OpcionCombo)cboRol.SelectedItem).Valor.ToString();
                        row.Cells["Rol"].Value = ((OpcionCombo)cboRol.SelectedItem).Texto.ToString();
                        row.Cells["EstadoValor"].Value = ((OpcionCombo)cboEstado.SelectedItem).Valor.ToString();
                        row.Cells["Estado"].Value = ((OpcionCombo)cboEstado.SelectedItem).Texto.ToString();

                        LimpiarTxt();
                    }
                    else
                    {
                        CapaPresentacion.DialogoSistema.Show(mensaje, "No se pudo actualizar el usuario", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                }
                else
                {
                    CapaPresentacion.DialogoSistema.Show("La contraseña no coincide!", "Mensaje del sistema", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                
            }
        }

        private void LimpiarTxt()
        {
            txtIndice.Clear();
            txtId.Text = "0";
            txtDocumento.Clear();
            txtNombreCompleto.Clear();
            txtCorreo.Clear();
            txtClave.Clear();
            txtClaveConfirmar.Clear();
            SeleccionarRolPredeterminado();
            cboEstado.SelectedIndex = 0;
            cboRol.Enabled = usuarioActual != null && usuarioActual.EsAdministradorPrincipal;
        }

        private void SeleccionarRolPredeterminado()
        {
            if (usuarioActual == null || !usuarioActual.EsAdministradorPrincipal) { SeleccionarRolEmpleado(); return; }
            if (cboRol.Items.Count > 0) cboRol.SelectedIndex = 0;
        }

        private void SeleccionarRolEmpleado()
        {
            foreach (OpcionCombo opcion in cboRol.Items)
                if (string.Equals(Convert.ToString(opcion.Texto), "EMPLEADO", StringComparison.OrdinalIgnoreCase))
                { cboRol.SelectedItem = opcion; return; }
            if (cboRol.Items.Count > 0) cboRol.SelectedIndex = 0;
        }

        private bool RolSeleccionadaEsEmpleado()
        {
            return cboRol.SelectedItem is OpcionCombo opcion &&
                string.Equals(Convert.ToString(opcion.Texto), "EMPLEADO", StringComparison.OrdinalIgnoreCase);
        }

        private void dgvData_CellPainting(object sender, DataGridViewCellPaintingEventArgs e)
        {
            if (e.RowIndex < 0)
            {
                return;
            }

            if (e.ColumnIndex == 0)
            {
                ExperienciaUsuario.PintarSeleccion(e);
            }
        }

        private void dgvData_CellContentClick(object sender, DataGridViewCellEventArgs e)
        {
            if (dgvData.Columns[e.ColumnIndex].Name == "btnSeleccionar")
            {
                int indice = e.RowIndex;

                if(indice >= 0)
                {
                    txtIndice.Text= indice.ToString();
                    txtId.Text = dgvData.Rows[indice].Cells["IdUsuario"].Value.ToString();
                    txtDocumento.Text= dgvData.Rows[indice].Cells["Documento"].Value.ToString();
                    txtNombreCompleto.Text= dgvData.Rows[indice].Cells["NombreCompleto"].Value.ToString();
                    txtCorreo.Text = dgvData.Rows[indice].Cells["Correo"].Value.ToString();
                    txtClave.Text= dgvData.Rows[indice].Cells["Clave"].Value.ToString();
                    txtClaveConfirmar.Text = dgvData.Rows[indice].Cells["Clave"].Value.ToString();

                    foreach (OpcionCombo oc in cboRol.Items)
                    {
                        if(Convert.ToInt32(oc.Valor) == Convert.ToInt32(dgvData.Rows[indice].Cells["IdRol"].Value))
                        {
                            cboRol.SelectedIndex = cboRol.Items.IndexOf(oc); ;
                            break;
                        }
                    }
                    cboRol.Enabled = usuarioActual != null && usuarioActual.EsAdministradorPrincipal &&
                        Convert.ToInt32(dgvData.Rows[indice].Cells["IdUsuario"].Value) != usuarioActual.IdUsuario;

                    foreach (OpcionCombo oc in cboEstado.Items)
                    {
                        if(Convert.ToInt32(oc.Valor) == Convert.ToInt32(dgvData.Rows[indice].Cells["EstadoValor"].Value))
                        {
                            cboEstado.SelectedIndex = cboEstado.Items.IndexOf(oc);
                            break;
                        }

                    }
                }
            }
        }

        private void btnCancelarUsuario_Click(object sender, EventArgs e)
        {
            LimpiarTxt();
        }

        private void btnEliminar_Click(object sender, EventArgs e)
        {
            if (Convert.ToInt32(txtId.Text) != 0)
            {
                if(CapaPresentacion.DialogoSistema.Show("¿Desea eliminar al usuario?", "Mensaje del sistema", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning)==DialogResult.OK)
                {
                    string mensaje = string.Empty;
                    Usuario ousuario = new Usuario
                    {
                        IdUsuario = Convert.ToInt32(txtId.Text)
                    };

                    if (usuarioActual == null || (!usuarioActual.EsAdministradorPrincipal && !usuarioActual.EsSuperAdministradorWeb))
                    {
                        CapaPresentacion.DialogoSistema.Show("No tienes permiso para administrar usuarios.", "Acceso restringido", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }
                    bool respuesta = new CN_Usuario().Eliminar(ousuario, usuarioActual.IdUsuario, out mensaje);

                    if (respuesta) 
                    {
                        dgvData.Rows.RemoveAt(Convert.ToInt32(txtIndice.Text)); LimpiarTxt(); 
                    }
                    else CapaPresentacion.DialogoSistema.Show(mensaje, "Mensaje del sistema", MessageBoxButtons.OK, MessageBoxIcon.Exclamation);
                }
            }
            /*string mensaje = string.Empty;
            Usuario objUsuario = new Usuario()
            {
                IdUsuario = Convert.ToInt32(txtId.Text),
                Documento = txtNombreCompleto.Text,
                NombreCompleto = txtNombreCompleto.Text,
                Correo = txtCorreo.Text,
                Clave = txtClave.Text,
                oRol = new Rol() { IdRol = Convert.ToInt32(((OpcionCombo)cboRol.SelectedItem).Valor) },
                Estado = Convert.ToInt32(((OpcionCombo)cboRol.SelectedItem).Valor) == 1 ? true : false
            };
            bool resultado = new CN_Usuario().Eliminar(objUsuario, out mensaje);fo

            if (resultado)
            {
                if (txtId.Text != "0")
                {
                    DataGridViewRow row = dgvData.Rows[Convert.ToInt32(txtIndice.Text)];
                    dgvData.Rows.Remove(row);
                    CapaPresentacion.DialogoSistema.ShowSuccess("Usuario eliminado correctamente.", "Eliminar");
                }
            }
            else
            {
                CapaPresentacion.DialogoSistema.Show(mensaje, "No se pudo eliminar el usuario", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }*/
        }

        private void btnBuscar_Click(object sender, EventArgs e)
        {
            string columnaFiltro = ((OpcionCombo)cboBuscar.SelectedItem).Valor.ToString();
            if (dgvData.Rows.Count > 0 && ((OpcionCombo)cboBuscar.SelectedItem).Valor.ToString() != "Estado") 
            {
                foreach (DataGridViewRow row in dgvData.Rows)
                {
                    if (row.Cells[columnaFiltro].Value.ToString().Trim().ToUpper().Contains(txtBusqueda.Text.Trim().ToUpper()))
                        row.Visible = true;
                    else
                        row.Visible = false;
                }
            }else if (((OpcionCombo)cboBuscar.SelectedItem).Valor.ToString() == "Estado"){

                bool buscado;
                if (txtBusqueda.Text.ToString().Trim().ToUpper() == "INACTIVO")
                    buscado = false;
                else
                    buscado = true;

                foreach (DataGridViewRow row in dgvData.Rows)
                {
                    bool estado;
                    if (row.Cells["Estado"].Value.ToString().Trim().ToUpper() == "INACTIVO")
                    {
                        estado = false;
                    }
                    else
                        estado = true;

                    if (buscado == estado)
                        row.Visible = true;
                    else
                        row.Visible = false;
                }
            }

            
        }

        private void btnCancelar_Click(object sender, EventArgs e)
        {
            txtBusqueda.Text = "";
            foreach (DataGridViewRow row in dgvData.Rows)
                row.Visible = true;
            cboBuscar.SelectedIndex = 0;
        }

        private void txtNombreCompleto_KeyPress(object sender, KeyPressEventArgs e)
        {
           
            if (char.IsLetter(e.KeyChar) || char.IsWhiteSpace(e.KeyChar) || char.IsControl(e.KeyChar))
            {
                e.Handled = false;
            }
            else
            {
              
                e.Handled = true;
            }
        }

    }
}

