file mkdir impl
file copy -force config/project_process_config.json impl/tang_primer_25k_process_config.json
open_project tang_primer_25k.gprj
set_option -top_module tang_primer_25k_top
set_option -output_base_name tang_primer_25k
run all
exit
