*** Settings ***
Library    SSHLibrary
Resource    api.resource

*** Variables ***
${SCENARIO}            install
${CLUSTER_USER}        admin
${CLUSTER_PASSWORD}    Nethesis,1234

*** Keywords ***
Retry test
    [Arguments]    ${keyword}
    Wait Until Keyword Succeeds    60 seconds    1 second    ${keyword}

Backend URL is reachable
    ${rc} =    Execute Command    curl -f ${backend_url}/sftpgo
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

VirtualHost foo.com URL is reachable
    ${rc} =    Execute Command    curl -H "Host: foo.com" -f ${backend_url}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

VirtualHost john.com URL is reachable
    ${rc} =    Execute Command    curl -H "Host: john.com" -f ${backend_url}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Runtime checks pass for PHP
    [Arguments]    ${version}
    # The image owns the extension lists and their checks, the suite keeps no list
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/verify.php
    Should Contain    ${output}    All runtime checks passed
    ${output}  ${rc} =    Execute Command    runagent -m ${module_id} podman exec php${version}-fpm php /usr/local/bin/verify-runtime.php
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    Should Contain    ${output}    All runtime checks passed

Login to cluster-admin
    New Page    https://${NODE_ADDR}/cluster-admin/
    Fill Text    text="Username"    ${CLUSTER_USER}
    Click    button >> text="Continue"
    Fill Text    text="Password"    ${CLUSTER_PASSWORD}
    Click    button >> text="Log in"
    Wait For Elements State    css=#main-content    visible    timeout=10s

Screenshot page
    [Arguments]    ${route}    ${title}    ${index}
    Go To    https://${NODE_ADDR}/cluster-admin/#/apps/${module_id}${route}
    Wait For Elements State    iframe >>> h2 >> text="${title}"    visible    timeout=10s
    # The page fills itself from several tasks: let them land
    Sleep    5s
    Take Screenshot    filename=${OUTPUT DIR}/browser/screenshot/${index}._${title}.png

Add module
    [Arguments]    ${image}
    ${output}  ${rc} =    Execute Command    add-module ${image} 1
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0
    RETURN    ${output}

*** Test Cases ***
Check if webserver is installed correctly
    # The update scenario starts from the NS8 stable release, then upgrades it below.
    # webserver is published in NethForge, which a new node has disabled.
    IF    '${SCENARIO}' == 'update'
        Run task    cluster/alter-repository    {"name":"nethforge","status":true}
        ${output} =    Wait Until Keyword Succeeds    5 times    10 seconds    Add module    webserver
    ELSE
        ${output} =    Add module    ${IMAGE_URL}
    END
    &{output} =    Evaluate    ${output}
    Set Suite Variable    ${module_id}    ${output.module_id}

Check if webserver can be configured
    ${rc} =    Execute Command    api-cli run module/${module_id}/configure-module --data '{"path":"/sftpgo","http2https": true,"sftp_tcp_port": 3092,"sftpgo_service": true}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Retrieve webserver backend URL
    # Assuming the test is running on a single node cluster
    ${response} =    Run task     module/traefik1/get-route    {"instance":"${module_id}"}
    Set Suite Variable    ${backend_url}    ${response['url']}

Check if webserver works as expected
    Retry test    Backend URL is reachable

Check if vhost 9001 can be created
    ${rc} =    Execute Command    api-cli run module/${module_id}/create-vhost --data '{"PhpVersion":"","ServerNames":["foo.com"],"MemoryLimit":512,"AllowUrlfOpen":"disabled","UploadMaxFilesize":4,"PostMaxSize":8,"MaxExecutionTime":0,"MaxFileUploads":20,"lets_encrypt":false,"http2https":false,"Indexes":"disabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can be updated
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":1024,"AllowUrlfOpen":"enabled","UploadMaxFilesize":8,"PostMaxSize":16,"MaxExecutionTime":100,"MaxFileUploads":40,"lets_encrypt":false,"http2https": false,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Create a page in the 9001 vhost
    ${rc} =    Execute Command    echo 'persisted-${module_id}' > /home/${module_id}/.local/share/containers/storage/volumes/websites/_data/9001/persist.html
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Update webserver to the image under test
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    ${rc} =    Execute Command
    ...    api-cli run update-module --data '{"force":true,"module_url":"${IMAGE_URL}","instances":["${module_id}"]}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if the configuration survives the update
    Skip If    '${SCENARIO}' != 'update'    scenario is ${SCENARIO}, nothing to update
    ${config} =    Run task    module/${module_id}/get-configuration    {}
    Should Be Equal    ${config['path']}    /sftpgo
    Should Be Equal As Integers    ${config['sftp_tcp_port']}    3092
    ${vhost} =    Set Variable    ${config['virtualhost'][0]}
    Should Be Equal As Integers    ${vhost['Port']}    9001
    Should Be Equal    ${vhost['ServerNames']}    ${{ ['foo.com', 'john.com'] }}
    Should Be Equal As Integers    ${vhost['MemoryLimit']}    1024

Retrieve virtualhost foo.com backend URL
    # Assuming the test is running on a single node cluster
    ${response} =    Run task     module/traefik1/get-route    {"instance":"${module_id}-foo.com"}
    Set Suite Variable    ${backend_url}    ${response['url']}

Check if virtualhost foo.com works as expected
    Retry test    VirtualHost foo.com URL is reachable

Retrieve virtualhost john.com backend URL
    # Assuming the test is running on a single node cluster
    ${response} =    Run task     module/traefik1/get-route    {"instance":"${module_id}-john.com"}
    Set Suite Variable    ${backend_url}    ${response['url']}

Check if virtualhost john.com works as expected
    Retry test    VirtualHost john.com URL is reachable

Check the page of the 9001 vhost is still served
    # Written before update-module: the update scenario checks the websites volume survives it
    ${output} =    Execute Command    curl -s -H "Host: john.com" ${backend_url}/persist.html
    Should Contain    ${output}    persisted-${module_id}

Create a phpinfo to the 9001 vhost
    ${output}  ${rc} =    Execute Command    echo '<?php phpinfo();?>' > /home/${module_id}/.local/share/containers/storage/volumes/websites/_data/9001/phpinfo.php
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0

Create a runtime check probe to the 9001 vhost
    ${output}  ${rc} =    Execute Command    echo '<?php require "/usr/local/bin/verify-runtime.php";' > /home/${module_id}/.local/share/containers/storage/volumes/websites/_data/9001/verify.php
    ...    return_rc=True
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can use PHP74
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"7.4","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP74 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 7.4 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 7.4
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 7.4
    Runtime checks pass for PHP    7.4

Check if vhost 9001 can use PHP80
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.0","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP80 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.0 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.0
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.0
    Runtime checks pass for PHP    8.0

Check if vhost 9001 can use PHP81
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.1","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP81 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.1 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.1
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.1
    Runtime checks pass for PHP    8.1

Check if vhost 9001 can use PHP82
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.2","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP82 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.2 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.2
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.2
    Runtime checks pass for PHP    8.2

Check if vhost 9001 can use PHP83
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.3","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP83 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.3 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.3
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.3
    Runtime checks pass for PHP    8.3

Check if vhost 9001 can use PHP84
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.4","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP84 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.4 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.4
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.4
    Runtime checks pass for PHP    8.4

Add a php-fpm custom setting to the 9001 vhost
    ${rc} =    Execute Command    runagent -m ${module_id} sh -c 'echo "env[TEST_VAR] = moved" >> /home/${module_id}/.config/state/php8.4-fpm-custom.d/dyn-9001.custom'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can use PHP85
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.5","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP85 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.5 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.5
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.5
    Runtime checks pass for PHP    8.5

Check the php-fpm custom settings apply right after the move to PHP 8.5
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Match Regexp    ${output}    TEST_VAR\\s*</td><td class="v">moved

Check the php-fpm custom file follows the vhost to PHP 8.5
    ${rc} =    Execute Command    test ! -e /home/${module_id}/.config/state/php8.4-fpm-custom.d/dyn-9001.custom && grep -qF 'env[TEST_VAR] = moved' /home/${module_id}/.config/state/php8.5-fpm-custom.d/dyn-9001.custom
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can use PHP86
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.6","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if virtualhost john.com works as expected after PHP86 update
    Retry test    VirtualHost john.com URL is reachable

Check if phpinfo.php uses PHP 8.6 with the custom settings
    ${output} =    Execute Command    curl -H "Host: john.com" ${backend_url}/phpinfo.php
    Should Contain    ${output}    PHP 8.6
    Should Contain    ${output}    <tr><td class="e">memory_limit</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">allow_url_fopen</td><td class="v">On</td><td class="v">On</td></tr>
    Should Contain    ${output}    <tr><td class="e">upload_max_filesize</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">post_max_size</td><td class="v">2000M</td><td class="v">2000M</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_execution_time</td><td class="v">3600</td><td class="v">3600</td></tr>
    Should Contain    ${output}    <tr><td class="e">max_file_uploads</td><td class="v">20000</td><td class="v">20000</td></tr>

Check the runtime verification passes for PHP 8.6
    Runtime checks pass for PHP    8.6

Check the php-fpm custom file follows the vhost to PHP 8.6
    ${rc} =    Execute Command    test ! -e /home/${module_id}/.config/state/php8.5-fpm-custom.d/dyn-9001.custom && grep -qF 'env[TEST_VAR] = moved' /home/${module_id}/.config/state/php8.6-fpm-custom.d/dyn-9001.custom
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can go back to a static site
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Retry test    VirtualHost john.com URL is reachable

Check the php-fpm custom file stays in place for a static site
    ${rc} =    Execute Command    grep -qF 'env[TEST_VAR] = moved' /home/${module_id}/.config/state/php8.6-fpm-custom.d/dyn-9001.custom
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Check if vhost 9001 can go back to PHP 8.4
    ${rc} =    Execute Command    api-cli run module/${module_id}/update-vhost --data '{"PhpVersion":"8.4","ServerNames":["foo.com","john.com"],"Port":9001,"MemoryLimit":2000,"AllowUrlfOpen":"enabled","UploadMaxFilesize":2000,"PostMaxSize":2000,"MaxExecutionTime":3600,"MaxFileUploads":20000,"lets_encrypt":true,"http2https":true,"Indexes":"enabled","status":"enabled"}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
    Retry test    VirtualHost john.com URL is reachable

Check the php-fpm custom file follows the vhost back to PHP 8.4
    ${rc} =    Execute Command    test ! -e /home/${module_id}/.config/state/php8.6-fpm-custom.d/dyn-9001.custom && grep -qF 'env[TEST_VAR] = moved' /home/${module_id}/.config/state/php8.4-fpm-custom.d/dyn-9001.custom
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0

Login to sftpgo as user 9001 password 9001
    Put File    ${CURDIR}/test-sftpgo-login.sh    /tmp/test-sftpgo-login.sh
    ${user} =    Set Variable    u3@domain.test
    ${out}  ${err}  ${rc} =    Execute Command
    ...    bash /tmp/test-sftpgo-login.sh
    ...    return_rc=True    return_stderr=True
    Log    Login helper stdout: ${out}
    Log    Login helper stderr: ${err}
    Log    Login helper stderr: ${rc}
    Should Be Equal As Integers    ${rc}  0
    should Be Empty    ${err}
    should Be Empty    ${out}

Login to sftpgo as user admin password admin
    Put File    ${CURDIR}/test-sftpgo-admin-login.sh    /tmp/test-sftpgo-admin-login.sh
    ${user} =    Set Variable    u3@domain.test
    ${out}  ${err}  ${rc} =    Execute Command
    ...    bash /tmp/test-sftpgo-admin-login.sh
    ...    return_rc=True    return_stderr=True
    Log    Login helper stdout: ${out}
    Log    Login helper stderr: ${err}
    Log    Login helper stderr: ${rc}
    Should Be Equal As Integers    ${rc}  0
    should Be Empty    ${err}
    should Be Empty    ${out}

Take screenshots of the module pages
    [Documentation]    Capture what cluster-admin shows, with the vhost still listed.
    ...                Tagged ui: skipped unless RUN_UI_TESTS is true, since it needs a browser.
    [Tags]    ui
    Import Library    Browser
    New Browser    chromium    headless=True
    New Context    ignoreHTTPSErrors=True    viewport={'width': 1280, 'height': 900}
    Login to cluster-admin
    Screenshot page    ${EMPTY}                   Status           1
    Screenshot page    ?page=virtualhosts         Virtual hosts    2
    Screenshot page    ?page=settings             Settings         3
    Screenshot page    ?page=about                About            4
    Close Browser

Check if vhost can be destroyed
    ${rc} =    Execute Command    api-cli run module/${module_id}/destroy-vhost --data '{"ServerNames": ["foo.com","john.com"],"port": 9001}'
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0


Check if webserver is removed correctly
    ${rc} =    Execute Command    remove-module --no-preserve ${module_id}
    ...    return_rc=True  return_stdout=False
    Should Be Equal As Integers    ${rc}  0
